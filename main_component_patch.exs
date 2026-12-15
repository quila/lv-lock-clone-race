Application.put_env(:sample, Example.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 5001],
  server: true,
  adapter: Bandit.PhoenixAdapter,
  live_view: [signing_salt: "aaaaaaaa"],
  secret_key_base: String.duplicate("a", 64)
)

Mix.install([
  {:bandit, "~> 1.5"},
  {:jason, "~> 1.0"},
  {:phoenix, "~> 1.8"},
  {:phoenix_live_view, "1.2.17"}
])

defmodule Example.ErrorView do
  def render(template, _), do: Phoenix.Controller.status_message_from_template(template)
end

defmodule Example.Item do
  use Phoenix.LiveComponent

  def render(assigns) do
    ~H"""
    <div id="item">I am a LiveComponent</div>
    """
  end
end

defmodule Example.Parent do
  use Phoenix.LiveComponent

  def render(assigns) do
    ~H"""
    <div id="parent">
      <div :if={@show}>
        <.live_component module={Example.Item} id="item" />
      </div>
    </div>
    """
  end

  # The component is shown again before the client's cids_will_destroy arrives.
  def handle_event("hide", _params, socket) do
    send(self(), :show)
    {:noreply, assign(socket, show: false)}
  end
end

defmodule Example.HomeLive do
  use Phoenix.LiveView, layout: {__MODULE__, :layout}

  # ?lock=outside puts the hook that pushes the slow event on an element that
  # is not an ancestor of the component.
  def mount(params, _session, socket) do
    {:ok, assign(socket, count: 0, outside: params["lock"] == "outside")}
  end

  def layout(assigns) do
    ~H"""
    <script src="/assets/phoenix/phoenix.js"></script>
    <script src="/assets/phoenix_live_view/phoenix_live_view.js"></script>
    <script>
      const Hide = {
        mounted() {
          this.el.addEventListener("click", () => {
            // The reply removes the component, and the client sends
            // cids_will_destroy. Then the other hook pushes a slow event, which
            // locks its element until the server has answered.
            this.pushEventTo("#parent", "hide", {}, () => window.dispatchEvent(new Event("push-slow")))
          })
        }
      }
      const Slow = {
        mounted() {
          window.addEventListener("push-slow", () => this.pushEvent("slow", {}))
        }
      }
      let liveSocket = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {hooks: {Hide, Slow}})
      liveSocket.connect()
      window.liveSocket = liveSocket
    </script>
    {@inner_content}
    """
  end

  def render(assigns) do
    ~H"""
    <button id="hide" phx-hook="Hide">Hide</button>
    <button id="bump" phx-click="bump">Bump ({@count})</button>
    <div :if={@outside} id="reporter" phx-hook="Slow"></div>
    <div id="wrapper" phx-hook={if !@outside, do: "Slow"}>
      <.live_component module={Example.Parent} id="parent" show={true} />
    </div>
    """
  end

  def handle_event("slow", _params, socket) do
    Process.sleep(500)
    {:noreply, socket}
  end

  def handle_event("bump", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  # Sent by the parent component: a component-only diff shows the item again.
  def handle_info(:show, socket) do
    send_update(Example.Parent, id: "parent", show: true)
    {:noreply, socket}
  end
end

defmodule Example.Router do
  use Phoenix.Router
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug(:accepts, ["html"])
  end

  scope "/", Example do
    pipe_through(:browser)

    live("/", HomeLive, :index)
  end
end

defmodule Example.Endpoint do
  use Phoenix.Endpoint, otp_app: :sample
  socket("/live", Phoenix.LiveView.Socket)

  plug(Plug.Static, from: {:phoenix, "priv/static"}, at: "/assets/phoenix")
  plug(Plug.Static, from: {:phoenix_live_view, "priv/static"}, at: "/assets/phoenix_live_view")

  plug(Example.Router)
end

{:ok, _} = Supervisor.start_link([Example.Endpoint], strategy: :one_for_one)
Process.sleep(:infinity)
