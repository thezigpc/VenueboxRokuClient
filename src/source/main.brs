sub Main(args as dynamic)
    port = CreateObject("roMessagePort")
    screen = CreateObject("roSGScreen")
    screen.setMessagePort(port)
    scene = screen.CreateScene("MainScene")
    screen.show()
    ' A box that installed the app starts it with its own address (and a one-time setup code).
    offer = { box: "", setup: "" }
    if type(args) = "roAssociativeArray" then
        for each key in offer
            if GetInterface(args[key], "ifString") <> invalid then offer[key] = args[key]
        end for
    end if
    scene.offer = offer
    while true
        msg = wait(0, port)
        if type(msg) = "roSGScreenEvent" and msg.isScreenClosed() then return
    end while
end sub
