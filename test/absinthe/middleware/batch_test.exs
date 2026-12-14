defmodule Absinthe.Middleware.BatchTest do
  use Absinthe.Case, async: true

  defmodule TimeoutModule do
    def arbitrary_fn_name(_, _) do
      :timer.sleep(2000)
    end
  end

  defmodule RaisingModule do
    def boom(_, _) do
      raise "kaboom"
    end
  end

  defmodule Schema do
    use Absinthe.Schema

    @organizations 1..3
                   |> Map.new(
                     &{&1,
                      %{
                        id: &1,
                        name: "Organization: ##{&1}"
                      }}
                   )
    @users 1..3
           |> Enum.map(
             &%{
               id: &1,
               name: "User: ##{&1}",
               organization_id: &1
             }
           )

    object :organization do
      field :id, :integer
      field :name, :string
    end

    object :user do
      field :name, :string

      field :organization, :organization do
        resolve fn user, _, _ ->
          batch({__MODULE__, :by_id}, user.organization_id, fn batch ->
            {:ok, Map.get(batch, user.organization_id)}
          end)
        end
      end
    end

    query do
      field :users, list_of(:user) do
        resolve fn _, _, _ -> {:ok, @users} end
      end

      field :organization, :organization do
        arg :id, non_null(:integer)

        resolve fn _, %{id: id}, _ ->
          batch({__MODULE__, :by_id}, id, fn batch ->
            {:ok, Map.get(batch, id)}
          end)
        end
      end

      field :ctx, :string do
        resolve fn _, _, _ ->
          batch({__MODULE__, :otel_ctx}, nil, fn batch ->
            {:ok, batch}
          end)
        end
      end

      field :timeout, :string do
        resolve fn _, _, _ ->
          batch(
            {TimeoutModule, :arbitrary_fn_name, %{arbitrary: :data}},
            nil,
            fn batch -> {:ok, batch} end,
            timeout: 1
          )
        end
      end

      field :raising, :string do
        resolve fn _, _, _ ->
          batch(
            {RaisingModule, :boom},
            nil,
            fn batch -> {:ok, batch} end
          )
        end
      end
    end

    def by_id(_, ids) do
      Map.take(@organizations, ids)
    end

    def otel_ctx(_, _) do
      OpenTelemetry.Ctx.get_value("stored_value", nil)
    end
  end

  test "can resolve a field using the normal async helper" do
    doc = """
    {
      users {
        organization {
          name
        }
      }
    }
    """

    expected_data = %{
      "users" => [
        %{"organization" => %{"name" => "Organization: #1"}},
        %{"organization" => %{"name" => "Organization: #2"}},
        %{"organization" => %{"name" => "Organization: #3"}}
      ]
    }

    assert {:ok, %{data: data}} = Absinthe.run(doc, Schema)
    assert expected_data == data
  end

  test "can resolve batched fields cross-query that have different data requirements and should emit telemetry events",
       %{test: test} do
    doc = """
    {
      users {
        organization {
          name
        }
      }
      organization(id: 1) {
        id
      }
    }
    """

    expected_data = %{
      "users" => [
        %{"organization" => %{"name" => "Organization: #1"}},
        %{"organization" => %{"name" => "Organization: #2"}},
        %{"organization" => %{"name" => "Organization: #3"}}
      ],
      "organization" => %{"id" => 1}
    }

    :ok =
      :telemetry.attach_many(
        "#{test}",
        [
          [:absinthe, :middleware, :batch, :start],
          [:absinthe, :middleware, :batch, :stop]
        ],
        &Absinthe.TestTelemetryHelper.send_to_pid/4,
        nil
      )

    assert {:ok, %{data: data}} = Absinthe.run(doc, Schema)
    assert expected_data == data

    assert_receive {:telemetry_event,
                    {[:absinthe, :middleware, :batch, :start], %{system_time: _},
                     %{id: _, batch_fun: _, batch_opts: _, batch_data: _}, _}}

    assert_receive {:telemetry_event,
                    {[:absinthe, :middleware, :batch, :stop], %{duration: _},
                     %{id: _, batch_fun: _, batch_opts: _, batch_data: _, result: _}, _}}
  end

  test "propagates the OTel context" do
    doc = """
    {ctx}
    """

    OpenTelemetry.Ctx.set_value("stored_value", "some_value")

    assert {:ok, %{data: %{"ctx" => "some_value"}}} == Absinthe.run(doc, Schema)
  end

  test "when batch task timeouts it emits telemetry event", %{test: test} do
    doc = """
    {timeout}
    """

    :ok =
      :telemetry.attach(
        "#{test}",
        [:absinthe, :middleware, :batch, :timeout],
        &Absinthe.TestTelemetryHelper.send_to_pid/4,
        pid: self()
      )

    pid =
      spawn(fn ->
        Absinthe.run(doc, Schema)
      end)

    wait_for_process_to_exit(pid)

    assert_receive {:telemetry_event,
                    {[:absinthe, :middleware, :batch, :timeout], %{},
                     %{
                       fn:
                         "{Absinthe.Middleware.BatchTest.TimeoutModule, :arbitrary_fn_name, %{arbitrary: :data}}",
                       timeout: 1
                     }, _}}
  end

  @tag :capture_log
  test "when batch function raises it emits an :exception telemetry event", %{test: test} do
    doc = """
    {raising}
    """

    :ok =
      :telemetry.attach_many(
        "#{test}",
        [
          [:absinthe, :middleware, :batch, :start],
          [:absinthe, :middleware, :batch, :exception]
        ],
        &Absinthe.TestTelemetryHelper.send_to_pid/4,
        pid: self()
      )

    on_exit(fn -> :telemetry.detach("#{test}") end)

    pid =
      spawn(fn ->
        Absinthe.run(doc, Schema)
      end)

    wait_for_process_to_exit(pid)

    assert_receive {:telemetry_event,
                    {[:absinthe, :middleware, :batch, :start], %{system_time: _},
                     %{id: start_id, batch_fun: {RaisingModule, :boom}}, _}}

    assert_receive {:telemetry_event,
                    {[:absinthe, :middleware, :batch, :exception], %{duration: _duration},
                     %{
                       id: stop_id,
                       batch_fun: {RaisingModule, :boom},
                       batch_opts: _,
                       batch_data: _,
                       kind: :error,
                       reason: %RuntimeError{message: "kaboom"},
                       stacktrace: _stacktrace
                     }, _}}

    assert start_id == stop_id
  end

  test "emits :task telemetry events from the process that runs the batch function",
       %{test: test} do
    doc = """
    {
      users {
        organization {
          name
        }
      }
    }
    """

    :ok =
      :telemetry.attach_many(
        "#{test}",
        [
          [:absinthe, :middleware, :batch, :task, :start],
          [:absinthe, :middleware, :batch, :task, :stop]
        ],
        &__MODULE__.send_with_process/4,
        pid: self()
      )

    on_exit(fn -> :telemetry.detach("#{test}") end)

    assert {:ok, %{data: _}} = Absinthe.run(doc, Schema)

    assert_receive {:telemetry_event,
                    {[:absinthe, :middleware, :batch, :task, :start], %{system_time: _},
                     %{batch_fun: {Schema, :by_id}, batch_opts: [], batch_data: batch_data}},
                    task_pid, [caller | _]}

    assert_receive {:telemetry_event,
                    {[:absinthe, :middleware, :batch, :task, :stop], %{duration: _},
                     %{batch_fun: {Schema, :by_id}}}, ^task_pid, _}

    assert Enum.sort(batch_data) == [1, 2, 3]
    assert caller == self()
    refute task_pid == self()
  end

  @tag :capture_log
  test "emits a :task :exception telemetry event when the batch function raises",
       %{test: test} do
    doc = """
    {raising}
    """

    :ok =
      :telemetry.attach(
        "#{test}",
        [:absinthe, :middleware, :batch, :task, :exception],
        &__MODULE__.send_with_process/4,
        pid: self()
      )

    on_exit(fn -> :telemetry.detach("#{test}") end)

    pid =
      spawn(fn ->
        Absinthe.run(doc, Schema)
      end)

    wait_for_process_to_exit(pid)

    assert_receive {:telemetry_event,
                    {[:absinthe, :middleware, :batch, :task, :exception], %{duration: _},
                     %{
                       batch_fun: {RaisingModule, :boom},
                       kind: :error,
                       reason: %RuntimeError{message: "kaboom"},
                       stacktrace: [_ | _]
                     }}, _task_pid, [^pid | _]}
  end

  def send_with_process(event, measurements, metadata, config) do
    send(
      config[:pid],
      {:telemetry_event, {event, measurements, metadata}, self(), Process.get(:"$callers")}
    )
  end

  defp wait_for_process_to_exit(pid) do
    :timer.sleep(1)
    if Process.alive?(pid), do: wait_for_process_to_exit(pid)
  end
end
