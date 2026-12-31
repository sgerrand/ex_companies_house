defmodule CompaniesHouse.Client.ReqTest do
  use ExUnit.Case, async: false

  import Req.Test, only: [verify_on_exit!: 1]

  doctest CompaniesHouse.Client.Req

  alias CompaniesHouse.Client
  alias CompaniesHouse.Client.Req, as: ReqClient

  setup :verify_on_exit!

  setup do
    api_key = "some API key"
    Application.put_env(:companies_house, :api_key, api_key)
    on_exit(fn -> Application.delete_env(:companies_house, :api_key) end)

    [api_key: api_key]
  end

  describe "new/1" do
    test "by default configures sandbox url" do
      client = ReqClient.new()

      assert Map.has_key?(client, :options)
      assert Map.has_key?(client.options, :base_url)
      assert client.options.base_url == "https://api-sandbox.company-information.service.gov.uk"
    end

    test "configures live url when given live environment" do
      client = ReqClient.new(%Client{environment: :live})

      assert Map.has_key?(client, :options)
      assert Map.has_key?(client.options, :base_url)
      assert client.options.base_url == "https://api.company-information.service.gov.uk"
    end

    test "configures sandbox url when given sandbox environment" do
      client = ReqClient.new(%Client{environment: :sandbox})

      assert Map.has_key?(client, :options)
      assert Map.has_key?(client.options, :base_url)
      assert client.options.base_url == "https://api-sandbox.company-information.service.gov.uk"
    end

    test "raises for unknown environment" do
      assert_raise ArgumentError, ~r/Unknown environment/, fn ->
        ReqClient.new(%Client{environment: :unknown})
      end
    end

    test "disables retries by default" do
      assert ReqClient.new().options.retry == false
    end

    test "reads retry behaviour from application config" do
      Application.put_env(:companies_house, :retry, :safe_transient)
      on_exit(fn -> Application.delete_env(:companies_house, :retry) end)

      assert ReqClient.new().options.retry == :safe_transient
    end

    test "raises error when api key is not configured" do
      assert Application.delete_env(:companies_house, :api_key) == :ok

      assert_raise(
        CompaniesHouse.Config.ConfigError,
        "API key not found in configuration",
        fn ->
          ReqClient.new(%Client{environment: :sandbox})
        end
      )
    end
  end

  describe "get/2" do
    setup [:setup_request]

    @tag path: "/get"
    test "requests expected path", c do
      Req.Test.expect(ReqClient, fn conn ->
        assert {conn.method, conn.request_path} == {"GET", c.path}
        assert ["Basic c29tZSBBUEkga2V5"] == Plug.Conn.get_req_header(conn, "authorization")
        Plug.Conn.send_resp(conn, 200, "fetched")
      end)

      {:ok, response} = ReqClient.get(c.url, c.client)
      assert "fetched" == response.body
    end
  end

  describe "get/3" do
    setup [:setup_request]

    @tag path: "/get"
    test "requests expected path", c do
      Req.Test.expect(ReqClient, fn conn ->
        assert {conn.method, conn.request_path} == {"GET", c.path}
        assert ["Basic c29tZSBBUEkga2V5"] == Plug.Conn.get_req_header(conn, "authorization")
        assert conn.query_string == "some=params"
        Plug.Conn.send_resp(conn, 200, "fetched")
      end)

      {:ok, response} = ReqClient.get(c.url, [some: "params"], c.client)
      assert "fetched" == response.body
    end
  end

  describe "network errors" do
    test "handles connection failures" do
      Req.Test.expect(ReqClient, &Req.Test.transport_error(&1, :econnrefused))

      url = "http://localhost/some-endpoint"
      client = %Client{environment: :sandbox}

      assert {:error, %{reason: :econnrefused}} = ReqClient.get(url, client)
    end
  end

  describe "error handling" do
    setup [:setup_request]

    @tag path: "/error"
    test "handles non-200 responses", c do
      Req.Test.expect(ReqClient, fn conn ->
        assert {conn.method, conn.request_path} == {"GET", c.path}
        Plug.Conn.send_resp(conn, 500, ~s({"error": "Internal server error"}))
      end)

      {:ok, response} = ReqClient.get(c.url, c.client)
      assert response.status == 500
      assert response.body == ~s({"error": "Internal server error"})
    end

    @tag path: "/json-error"
    test "handles malformed JSON", c do
      Req.Test.expect(ReqClient, fn conn ->
        assert {conn.method, conn.request_path} == {"GET", c.path}
        Plug.Conn.send_resp(conn, 200, "{malformed json")
      end)

      {:ok, response} = ReqClient.get(c.url, c.client)
      assert response.status == 200
      assert response.body == "{malformed json"
    end
  end

  defp setup_request(%{path: path}) do
    [client: %Client{environment: :sandbox}, url: "http://localhost#{path}"]
  end
end
