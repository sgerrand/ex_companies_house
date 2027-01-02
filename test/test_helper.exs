ExUnit.start()

# Send every request to Req.Test instead of the network.
Req.default_options(plug: {Req.Test, CompaniesHouse.Client.Req})
