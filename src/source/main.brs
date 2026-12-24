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
    ' A launch that comes while we run arrives here instead of restarting the app.
    input = CreateObject("roInput")
    input.setMessagePort(port)
    facts = { screensaver: screensaverMinutes(), launches: 0 }
    scene.facts = facts
    scene.offer = offer
    while true
        msg = wait(60000, port)
        if type(msg) = "roSGScreenEvent" and msg.isScreenClosed() then return
        if type(msg) = "roInputEvent" then
            facts.launches = facts.launches + 1
            scene.facts = facts
        end if
        ' Staff may switch the screensaver off while the app is open.
        saver = screensaverMinutes()
        if saver <> facts.screensaver then
            facts.screensaver = saver
            scene.facts = facts
        end if
    end while
end sub

' Minutes until the TV's own screensaver starts: 0 = off, -1 = the TV won't say.
function screensaverMinutes() as integer
    try
        return CreateObject("roAppManager").getScreensaverTimeout()
    catch e
        return -1
    end try
end function
