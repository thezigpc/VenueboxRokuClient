sub init()
    m.top.functionName = "follow"
end sub

sub follow()
    url = m.top.url
    port = CreateObject("roMessagePort")
    last = ""
    etag = ""
    refresh = 5
    m.top.observeField("poke", port)
    since = CreateObject("roTimespan")
    m.answered = CreateObject("roTimespan") ' since the last 200 or 304
    m.maxAge = 0 ' of the scene that is up; 0: it may stay
    while true
        poked = false
        since.mark()
        x = CreateObject("roUrlTransfer")
        x.setUrl(url)
        x.setCertificatesFile("common:/certs/ca-bundle.crt")
        x.initClientCertificates()
        x.setMessagePort(port)
        cookie = m.top.cookie
        if cookie <> invalid and cookie.header <> "" and cookie.origin = originOf(url) then x.addHeader("Cookie", cookie.header)
        if etag <> "" then x.addHeader("If-None-Match", etag)
        x.asyncGetToString()
        code = -1
        while code < 0 and since.totalMilliseconds() < 10000
            msg = wait(500, port)
            if tooOld() then
                last = ""
                etag = ""
            end if
            if type(msg) = "roUrlEvent" then
                if msg.getSourceIdentity() = x.getIdentity() then code = msg.getResponseCode()
                if code < 0 then exit while
            else if type(msg) = "roSGNodeEvent" then
                poked = true ' it changed again while we were asking: ask once more
            end if
        end while
        if code < 0 then x.asyncCancel()
        ' On any problem the last good scene stays up: a TV never goes blank over a network blip.
        if code = 304 then m.answered.mark()
        if code = 200 then
            body = msg.getString()
            if body = last then
                m.answered.mark()
            else
                scene = invalid
                problem = "The app's scene can't be read."
                if Len(body) > 262144 then
                    problem = "The app's scene is too big."
                else
                    json = ParseJson(body)
                    scene = readScene(json, url)
                    if type(json) = "roAssociativeArray" and isNumber(json["v"]) and json["v"] > 1 then problem = "This page needs a newer Venuebox app on the TV."
                end if
                if scene = invalid then
                    m.top.problem = problem
                else
                    last = body
                    etag = ""
                    headers = msg.getResponseHeaders()
                    for each name in headers
                        if LCase(name) = "etag" then etag = headers[name]
                    end for
                    refresh = scene.refresh
                    m.answered.mark()
                    m.maxAge = scene.maxAge
                    scene.at = UpTime(0) ' countdowns run from here, not from the TV's clock
                    m.top.scene = scene
                end if
            end if
        else if code <> 304 then
            m.top.problem = "The app didn't send its page."
        end if
        while not poked and since.totalMilliseconds() < refresh * 1000
            poked = type(wait(1000, port)) = "roSGNodeEvent"
            if tooOld() then ' ask for all of it again, not just for news
                last = ""
                etag = ""
            end if
        end while
        ' At most one fetch a second, however often the box says so.
        early = 1000 - since.totalMilliseconds()
        if early > 0 then sleep(early)
    end while
end sub

' Takes the scene down once, when its app hasn't answered for as long as the scene allows.
function tooOld() as boolean
    if m.maxAge = 0 or m.answered.totalSeconds() < m.maxAge then return false
    m.maxAge = 0
    m.top.expired = true
    return true
end function
