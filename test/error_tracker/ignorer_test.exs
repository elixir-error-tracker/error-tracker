defmodule ErrorTracker.IgnorerTest do
  use ErrorTracker.Test.Case

  setup context do
    if ignorer = context[:ignorer] do
      previous_setting = Application.get_env(:error_tracker, :ignorer)
      Application.put_env(:error_tracker, :ignorer, ignorer)
      # Ensure that the application env is restored after each test
      on_exit(fn -> Application.put_env(:error_tracker, :ignorer, previous_setting) end)
    end

    []
  end

  @tag ignorer: ErrorTracker.EveryErrorIgnorer
  test "with an ignorer ignores errors" do
    assert :noop = report_error(fn -> raise "[IGNORE] Sample error" end)
    assert %ErrorTracker.Occurrence{} = report_error(fn -> raise "Sample error" end)
  end

  @tag ignorer: ErrorTracker.ClientErrorIgnorer
  test "an ignorer can decide based on the reported exception" do
    assert :noop = report_error(fn -> raise ErrorTracker.NotFoundError end)
    assert %ErrorTracker.Occurrence{} = report_error(fn -> raise "Sample error" end)
  end

  @tag ignorer: ErrorTracker.ExceptionForwardingIgnorer
  test "the ignorer receives the exception, or nil for throws and exits" do
    report_error(fn -> raise ErrorTracker.NotFoundError end)
    assert_received {:ignorer_exception, %ErrorTracker.NotFoundError{}}

    report_error(fn -> :erlang.error(:badarith) end)
    assert_received {:ignorer_exception, %ArithmeticError{}}

    report_error(fn -> throw(:sample) end)
    assert_received {:ignorer_exception, nil}

    report_error(fn -> exit(:sample) end)
    assert_received {:ignorer_exception, nil}
  end

  test "the exception is not stored" do
    occurrence = report_error(fn -> raise "Sample error" end)

    assert repo().get!(ErrorTracker.Error, occurrence.error_id).exception == nil
  end

  @tag ignorer: false
  test "without an ignorer does not ignore errors" do
    assert %ErrorTracker.Occurrence{} = report_error(fn -> raise "[IGNORE] Sample error" end)
    assert %ErrorTracker.Occurrence{} = report_error(fn -> raise "Sample error" end)
  end
end

defmodule ErrorTracker.EveryErrorIgnorer do
  @moduledoc false
  @behaviour ErrorTracker.Ignorer

  @impl true
  def ignore?(error, _context) do
    String.contains?(error.reason, "[IGNORE]")
  end
end

defmodule ErrorTracker.NotFoundError do
  @moduledoc false
  defexception message: "not found", plug_status: 404
end

defmodule ErrorTracker.ClientErrorIgnorer do
  @moduledoc false
  @behaviour ErrorTracker.Ignorer

  @impl true
  def ignore?(%ErrorTracker.Error{exception: exception}, _context) when is_exception(exception) do
    Plug.Exception.status(exception) < 500
  end

  def ignore?(_error, _context), do: false
end

defmodule ErrorTracker.ExceptionForwardingIgnorer do
  @moduledoc false
  @behaviour ErrorTracker.Ignorer

  @impl true
  def ignore?(%ErrorTracker.Error{exception: exception}, _context) do
    send(self(), {:ignorer_exception, exception})
    false
  end
end
