sub init()
    for each id in ["title", "code", "detail", "hint", "boxes", "video", "native", "captions", "capBack", "cap1", "cap2", "announcement", "annBack", "annText", "identify", "idText", "retryTimer", "captionTimer", "annTimer", "identifyTimer", "reportTimer", "box", "dark", "bar", "barTitle", "barTime", "barLine", "barDone", "barTimer"]
        m[id] = m.top.findNode(id)
    end for
    ' A system font at our own size (an inline <Font> with a system font draws nothing in the simulator).
    sizes = { brand: 44, title: 64, code: 200, detail: 38, hint: 28, cap1: 63, cap2: 63, annText: 50, idText: 140, barTitle: 40, barTime: 34 }
    for each id in sizes
        m.top.findNode(id).font.size = sizes[id]
    end for
    m.page = invalid ' the box's last "show"
    m.movie = invalid ' { title, goal, waited } while a video link plays over it
    m.since = CreateObject("roTimespan") ' since the box last welcomed us
    m.barRoom = 0 ' how much of the bottom an announcement takes
    m.mode = "" ' what's on: "page" (stream), "scene" (native), "movie" or ""
    m.link = { state: "searching" } ' the box task's last status
    m.boxList = []
    m.ann = invalid
    m.capRows = 0 ' caption lines up now, and the size they were asked to be
    m.capSize = 63
    m.news = {} ' for the next state message: effects or screensaver, when changed
    m.test = invalid ' the screen test, while it is open

    m.box.observeField("status", "onStatus")
    m.box.observeField("inbox", "onMessage")
    m.video.observeField("state", "onVideoState")
    m.video.observeField("position", "onPosition")
    m.native.observeField("state", "onNativeState")
    m.native.observeField("captions", "placeWords")
    m.boxes.observeField("itemSelected", "onBoxPicked")
    m.retryTimer.observeField("fire", "startPage")
    m.captionTimer.observeField("fire", "hideCaptions")
    m.annTimer.observeField("fire", "endAnnouncement")
    m.identifyTimer.observeField("fire", "hideIdentify")
    m.reportTimer.observeField("fire", "reportMovie")
    m.barTimer.observeField("fire", "hideBar")
    drawPanel()
    m.top.setFocus(true)
end sub

sub onOffer()
    m.box.offer = m.top.offer
    m.box.control = "RUN"
end sub

' ---------------------------------------------------------------- status panel (no page showing)

sub onStatus(event as object)
    m.link = event.getData()
    if m.link.state = "choose" then showBoxes(m.link.boxes)
    ' Not paired any more: whatever was on belonged to the old box.
    if m.link.state = "pairing" or m.link.state = "searching" then
        clearPage()
    end if
    if m.link.state = "connected" then
        m.since.mark()
        reportMovie() ' a movie played on while the box was away: its new session doesn't know
    end if
    drawPanel()
end sub

sub drawPanel()
    s = m.link
    where = strOr(s.box, "")
    if where = "" then where = "the box"
    title = ""
    code = ""
    detail = ""
    hint = "Press * for options"
    if s.state = "searching" then
        title = "Looking for your box..."
    else if s.state = "notfound" then
        title = "No box found on this network"
        detail = "Check that the box is on and that this Roku is on the same network. Still looking."
        hint = "Press OK to type the box's address"
    else if s.state = "choose" then
        title = "Which box is this TV for?"
    else if s.state = "reaching" then
        title = "Connecting to " + where + "..."
    else if s.state = "unreachable" then
        title = "Can't reach " + where
        detail = strOr(s.detail, "")
    else if s.state = "pairing" then
        title = "Pair this TV with " + where
        code = Left(s.code, 3) + " " + Mid(s.code, 4)
        detail = "On the box's TVs page, find Venuebox apps and type this code."
    else if s.state = "connecting" or s.state = "offline" then
        title = "Connecting to " + where + "..."
        if s.state = "offline" or strOr(s.detail, "") <> "" then detail = "The box isn't answering. This TV reconnects by itself." + Chr(10) + "(" + s.address + ": " + strOr(s.detail, "") + ")"
    else if m.page <> invalid and m.page.playable then
        title = strOr(m.page.title, "")
        detail = "Loading..."
        if m.page.scene and m.page.failed then detail = m.native.problem
        hint = ""
        if m.page.failed and not m.page.scene then detail = "Waiting for the picture from the box..."
    else
        title = strOr(s.name, "")
        detail = "Connected to " + where
        hint = ""
        if m.page <> invalid and not m.page.idle then detail = strOr(m.page.title, "This page") + " can't be shown on a Roku yet. The box has to send it as a video stream."
    end if
    m.title.text = title
    m.code.text = code
    m.detail.text = detail
    if code = "" then m.detail.translation = [260, 480] else m.detail.translation = [260, 720]
    m.hint.text = hint
    choosing = s.state = "choose"
    if m.boxes.visible and not choosing then m.top.setFocus(true)
    m.boxes.visible = choosing
end sub

sub showBoxes(found as object)
    m.boxList = found
    root = CreateObject("roSGNode", "ContentNode")
    for each b in found
        root.createChild("ContentNode").title = b.name + "  (" + b.address + ")"
    end for
    root.createChild("ContentNode").title = "Type an address"
    m.boxes.content = root
    m.boxes.visible = true
    m.boxes.setFocus(true)
end sub

sub onBoxPicked()
    i = m.boxes.itemSelected
    if i >= m.boxList.count() then
        askAddress()
    else
        b = m.boxList[i]
        m.box.command = { kind: "box", address: b.address, id: b.id, name: b.name }
    end if
end sub

' ---------------------------------------------------------------- messages from the box

sub onMessage(event as object)
    msg = event.getData()
    kind = msg["type"]
    if kind = "show" then
        showPage(msg)
    else if kind = "off" then
        clearPage()
        sendState("", "off")
        drawPanel()
    else if kind = "cookie" then
        if m.page <> invalid and m.page.scene then
            m.page.cookie = screenCookie(msg["cookie"])
            m.native.cookie = m.page.cookie
        end if
    else if kind = "scene" then
        if m.mode = "scene" then m.native.poke = true
    else if kind = "reload" then
        if m.mode <> "movie" then startPage()
    else if kind = "video" then
        videoOp(msg)
    else if kind = "caption" then
        drawCaption(msg)
    else if kind = "announcement" then
        setAnnouncement(msg)
    else if kind = "identify" then
        m.idText.text = strOr(msg["label"], "")
        m.identify.visible = true
        restart(m.identifyTimer)
    else if kind = "preview" then
        send({ "type": "preview", "requestId": msg["requestId"], "screen": "main", "error": "a Roku can't take a picture of its screen" })
    end if
end sub

sub send(msg as object)
    m.box.outbox = msg
end sub

sub sendState(showing as string, status as string, detail = "" as string)
    msg = { "type": "state", "screen": "main", "showing": showing, "status": status, "detail": detail }
    msg.append(m.news)
    m.news = {}
    send(msg)
end sub

sub restart(timer as object)
    timer.control = "stop"
    timer.control = "start"
end sub

' ---------------------------------------------------------------- the page (an HLS stream)

sub showPage(msg as object)
    url = strOr(msg["url"], "")
    scene = msg["kind"] = "scene"
    playable = (msg["kind"] = "hls" or scene) and isHttpUrl(url)
    mode = "page"
    if scene then mode = "scene"
    ' After a reconnect the box sends the same page again: leave a running picture alone.
    same = m.page <> invalid and m.page.url = url and playable and m.mode = mode and not m.page.failed
    loaded = same and m.page.loaded
    ' Under a movie, the same page again (after a reconnect) or the first one after the start
    ' (sent at about the same time as the movie) isn't somebody choosing another page.
    under = m.movie <> invalid and m.page = invalid and m.since.totalSeconds() < 10
    if m.movie <> invalid and m.page <> invalid then under = m.page.url = url
    m.page = { url: url, title: msg["title"], playable: playable, scene: scene, failed: false, loaded: false, idle: LCase(Left(url, 5)) = "data:" }
    m.page.loaded = loaded
    m.page.cookie = screenCookie(msg["cookie"])
    if scene then m.native.cookie = m.page.cookie
    if under then
        reportMovie()
    else if m.movie <> invalid then
        endMovie("stopped", "")
    else if same then
        sendPageState()
    else
        startPage()
    end if
end sub

sub startPage()
    m.retryTimer.control = "stop"
    if m.movie <> invalid then return
    stopPlayer()
    if m.page = invalid then return
    m.page.loaded = false
    if m.page.playable and m.page.scene then
        m.mode = "scene"
        m.native.visible = true
        m.native.cookie = m.page.cookie
        m.native.url = m.page.url
    else if m.page.playable then
        content = CreateObject("roSGNode", "ContentNode")
        content.url = m.page.url
        content.streamFormat = "hls"
        content.live = true
        play(content, "page")
    end if
    sendPageState()
    drawPanel()
    drawAnnouncement()
end sub

' Nothing to show any more. The player stops first: the overlays look at the page it was on.
sub clearPage()
    m.movie = invalid
    m.reportTimer.control = "stop"
    stopPlayer()
    m.page = invalid
    clearOverlays()
end sub

sub sendPageState()
    if m.page = invalid then return
    if not m.page.playable then
        ' An idle page is a whole document in a data: link: don't send it back.
        shown = m.page.url
        if m.page.idle then shown = "idle screen"
        sendState(shown, "error", "A Roku can't open web pages: the box has to send this as a video stream.")
    else if m.page.failed then
        detail = "The stream stopped. Trying again."
        if m.page.scene then detail = m.native.problem + " Trying again."
        sendState(m.page.url, "error", detail)
    else if m.page.loaded then
        sendState(m.page.url, "playing")
    else
        sendState(m.page.url, "loading")
    end if
end sub

' ---------------------------------------------------------------- the player

sub play(content as object, mode as string)
    m.mode = mode
    m.video.content = content
    m.video.visible = true
    m.video.control = "play"
end sub

sub stopPlayer()
    m.mode = "" ' first: the player's own "stopped" is then ignored
    m.retryTimer.control = "stop"
    m.video.control = "stop"
    m.video.visible = false
    m.dark.visible = false
    hideBar()
    if m.native.url <> "" then m.native.url = ""
    m.native.visible = false
end sub

' A native scene started, or can't be fetched (it keeps trying by itself).
sub onNativeState()
    if m.mode <> "scene" then return
    m.page.loaded = m.native.state = "playing"
    m.page.failed = m.native.state = "error"
    sendPageState()
    drawPanel()
    drawAnnouncement()
end sub

sub onVideoState()
    state = m.video.state
    if m.mode = "page" then
        if state = "error" or state = "finished" then
            m.page.failed = true
            m.page.loaded = false
            m.video.visible = false
            restart(m.retryTimer)
            drawPanel()
        else if state = "playing" then
            m.page.failed = false
            m.page.loaded = true
            m.video.visible = true
        end if
        if state = "error" or state = "finished" or state = "playing" or state = "buffering" then sendPageState()
        drawAnnouncement()
    else if m.mode = "movie" then
        if state = "error" then
            endMovie("error", videoProblem(m.video.errorCode))
        else if state = "finished" then
            endMovie("stopped", "")
        else if state = "playing" or state = "paused" or state = "buffering" then
            m.movie.waited.mark()
            showBar()
            reportMovie()
        end if
    end if
end sub

' ---------------------------------------------------------------- video links (movies)
' The link carries the media server's key: never print it, store it or send it back.

function movieState() as string
    if m.movie = invalid then return "stopped"
    if m.video.state = "playing" or m.video.state = "paused" then return m.video.state
    return "loading"
end function

sub addPosition(msg as object)
    if m.movie = invalid then return
    msg["position"] = Int(movieAt())
    if m.video.duration > 0 then msg["duration"] = Int(m.video.duration)
end sub

' Where the movie is. Until the player has got to where it was sent (a start part-way, a jump)
' it still names the old place, or 0: then this is the place it was sent to.
function movieAt() as double
    if m.movie.goal >= 0 then return m.movie.goal
    return m.video.position
end function

sub onPosition()
    if m.movie = invalid then return
    if m.movie.goal >= 0 and m.video.state = "playing" then
        ' A jump lands on the nearest key frame. If it lands far off, believe the player after 5 s.
        if Abs(m.video.position - m.movie.goal) < 12 or m.movie.waited.totalSeconds() >= 5 then m.movie.goal = -1
    end if
    if m.bar.visible then drawBar()
end sub

sub jumpTo(at as double)
    m.movie.goal = clampSeek(at, m.video.duration)
    m.movie.waited.mark()
    m.video.seek = m.movie.goal
    showBar()
end sub

sub reportMovie()
    if m.movie = invalid then return
    msg = { "type": "video-state", "screen": "main", "state": movieState() }
    addPosition(msg)
    send(msg)
end sub

sub endMovie(state as string, message as string)
    if m.movie = invalid then return
    msg = { "type": "video-state", "screen": "main", "state": state }
    addPosition(msg)
    if message <> "" then msg["message"] = message
    m.movie = invalid
    m.reportTimer.control = "stop"
    stopPlayer()
    send(msg)
    startPage()
    drawPanel()
    drawAnnouncement()
end sub

sub videoOp(msg as object)
    op = msg["op"]
    reply = { "type": "video-reply", "requestId": msg["requestId"], "ok": true }
    if op = "play" then
        if not isHttpUrl(msg["url"]) then
            reply["ok"] = false
            reply["reason"] = "unsupported"
            reply["message"] = "Not a video link."
        else
            content = CreateObject("roSGNode", "ContentNode")
            content.url = msg["url"]
            content.title = strOr(msg["title"], "")
            content.streamFormat = videoFormat(msg["mime"], msg["url"])
            if isNumber(msg["startAt"]) then content.playStart = Int(msg["startAt"])
            stopPlayer()
            hideCaptions()
            m.movie = { title: content.title, goal: -1, waited: CreateObject("roTimespan") }
            if content.playStart > 0 then m.movie.goal = content.playStart
            m.dark.visible = true
            play(content, "movie")
            showBar()
            restart(m.reportTimer)
            drawAnnouncement()
        end if
    else if op = "status" then
        reply["state"] = movieState()
        addPosition(reply)
    else if op <> "stop" and m.movie = invalid then
        reply["ok"] = false
        reply["reason"] = "error"
        reply["message"] = "Nothing is playing on this TV."
    else if op = "pause" or op = "resume" then
        m.video.control = op
    else if op = "seek" and isNumber(msg["position"]) then
        jumpTo(msg["position"])
    else if op <> "stop" then
        reply["ok"] = false
        reply["reason"] = "unsupported"
        reply["message"] = "This Roku app can't do that yet."
    end if
    send(reply)
    if op = "stop" then endMovie("stopped", "")
end sub

' The bar with the title and the time: while it loads, and for 5 seconds after a change.
sub showBar()
    m.bar.visible = true
    m.barTimer.control = "stop"
    if movieState() <> "loading" then m.barTimer.control = "start"
    drawBar()
end sub

sub drawBar()
    m.bar.translation = [0, 1080 - m.barRoom - 170]
    m.barTitle.text = m.movie.title
    state = movieState()
    words = clockTime(movieAt())
    long = m.video.duration
    if long > 0 then words = words + " / " + clockTime(long)
    if state = "loading" then words = "Loading..."
    if state = "paused" then words = "Paused   " + words
    m.barTime.text = words
    m.barLine.visible = long > 0
    m.barDone.visible = long > 0
    if long > 0 then
        part = movieAt() / long
        if part > 1 then part = 1
        m.barDone.width = 1800 * part
    end if
end sub

sub hideBar()
    m.barTimer.control = "stop"
    m.bar.visible = false
end sub

' ---------------------------------------------------------------- captions and announcements

sub drawCaption(msg as object)
    lines = []
    if type(msg["lines"]) = "roArray" then
        for each l in msg["lines"]
            lines.push({ text: strOr(l, ""), color: "0xFFFFFFFF" })
        end for
    end if
    part = strOr(msg["partial"], "")
    if part <> "" then lines.push({ text: part, color: "0xC4C8D4FF" })
    if msg["clear"] = true or lines.count() = 0 then
        hideCaptions()
        return
    end if
    if m.movie <> invalid then return
    size = 63
    style = msg["style"]
    if style = invalid then style = {}
    if style["size"] = "small" then size = 47
    if style["size"] = "large" then size = 88
    m.capSize = size
    m.capRows = 0
    for i = 1 to 2
        label = m["cap" + i.toStr()]
        at = i - 1
        if lines.count() > 2 then at = lines.count() - 3 + i
        if at < lines.count() then
            text = lines[at].text
            if style["caps"] = true then text = UCase(text)
            label.text = text
            label.color = lines[at].color
            m.capRows = m.capRows + 1
        else
            label.text = ""
        end if
    end for
    m.captions.visible = true
    placeWords()
    restart(m.captionTimer)
end sub

' ---------------------------------------------------------------- where they go

' Captions and the announcement: in the scene's own box when it names one, else as bars
' across the screen.
sub placeWords()
    ann = m.announcement.visible
    cap = m.captions.visible and m.capRows > 0
    m.barRoom = 0
    area = m.native.captions
    if m.mode = "scene" and area <> invalid and area.w > 0 then
        wordsInBox(area, ann, cap)
        return
    end if
    if ann then
        tall = sizeAnnouncement(1920, 50, 0) + 20
        top = 0
        if m.ann.bottom then
            top = 1080 - tall
            m.barRoom = tall
        end if
        plateAt(m.announcement, m.annBack, 0, top, 1920, tall)
        m.annText.translation = [60, 18]
    end if
    if cap then
        room = 0
        if ann and m.ann.bottom then room = tall
        high = sizeCaptions(1920, m.capSize, m.capRows) + 16
        plateAt(m.captions, m.capBack, 0, 1080 - room - high, 1920, high)
        for each label in [m.cap1, m.cap2]
            label.translation = [60, label.translation[1] + 8]
        end for
    end if
end sub

' The announcement above, captions below. Both shrink together to 28 pixels at the smallest;
' if they still don't fit, the newest caption line alone, and then only the announcement.
sub wordsInBox(area as object, ann as boolean, cap as boolean)
    size = 50
    if cap then size = m.capSize
    rows = m.capRows
    while true
        annSize = size
        if annSize > 50 then annSize = 50
        annTall = 0
        if ann then annTall = sizeAnnouncement(area.w, annSize, 0)
        capTall = 0
        if cap then capTall = sizeCaptions(area.w, size, rows)
        if annTall + capTall <= area.h then exit while
        if size > 28 then
            size = size - 5
            if size < 28 then size = 28
        else if cap and rows > 1 then
            rows = 1
            size = m.capSize
        else if ann and cap then
            cap = false
            size = 50
        else if ann then
            annTall = sizeAnnouncement(area.w, 28, area.h)
            exit while
        else
            exit while
        end if
    end while
    if ann then
        plateAt(m.announcement, m.annBack, area.x, area.y, area.w, annTall)
        m.annText.translation = [20, 8]
    end if
    if cap then
        plateAt(m.captions, m.capBack, area.x, area.y + area.h - capTall, area.w, capTall)
    else
        m.captions.translation = [0, 1080] ' no room: off the screen until the announcement ends
    end if
end sub

sub plateAt(group as object, back as object, x as integer, y as integer, w as integer, h as integer)
    back.width = w
    back.height = h
    group.translation = [x, y]
end sub

' Lays the announcement out at this size and says how tall it is. most: cut it off there.
function sizeAnnouncement(w as integer, size as integer, most as integer) as integer
    side = 20
    if w = 1920 then side = 60
    m.annText.font.size = size
    m.annText.width = w - 2 * side
    m.annText.maxLines = 0
    if most > 0 then
        lines = Int((most - 16) / (size * 1.35))
        if lines < 1 then lines = 1
        m.annText.maxLines = lines
        return most
    end if
    return Int(m.annText.boundingRect().height) + 16
end function

' The newest `rows` caption lines, narrower than asked when a line is too long for a small box.
function sizeCaptions(w as integer, size as integer, rows as integer) as integer
    side = 20
    if w = 1920 then side = 60
    for i = 1 to 2
        label = m["cap" + i.toStr()]
        label.font.size = size
        if w < 1920 and label.text <> "" then
            label.width = 0
            wide = label.boundingRect().width
            if wide > w - 2 * side then
                small = Int(size * (w - 2 * side) / wide)
                if small < 28 then small = 28
                label.font.size = small
            end if
        end if
        label.width = w - 2 * side
    end for
    tall = Int(size * 1.35)
    m.cap1.visible = rows = m.capRows
    at = 0
    if m.cap1.visible then
        m.cap1.translation = [side, 8]
        at = 1
    end if
    m.cap2.translation = [side, 8 + at * tall]
    return 16 + rows * tall
end function

sub hideCaptions()
    m.captionTimer.control = "stop"
    m.captions.visible = false
    m.capRows = 0
    m.cap1.text = ""
    m.cap2.text = ""
end sub

sub setAnnouncement(msg as object)
    text = strOr(msg["text"], "")
    if msg["clear"] = true or text = "" then
        endAnnouncement()
        return
    end if
    secs = -1
    if isNumber(msg["remaining"]) then
        secs = msg["remaining"]
    else if strOr(msg["until"], "") <> "" then
        ends = CreateObject("roDateTime")
        ends.fromISO8601String(msg["until"])
        secs = ends.asSeconds() - CreateObject("roDateTime").asSeconds()
    end if
    m.annTimer.control = "stop"
    if secs = 0 or secs < -1 then
        endAnnouncement()
        return
    end if
    colors = msg["colors"]
    if colors = invalid then colors = {}
    m.ann = { bottom: msg["position"] = "bottom" }
    m.annText.text = text
    m.annText.color = hexColor(colors["text"], "0xF4F6FFFF")
    m.annBack.color = hexColor(colors["background"], "0x101528FF")
    if secs > 0 then
        m.annTimer.duration = secs
        m.annTimer.control = "start"
    end if
    drawAnnouncement()
end sub

' Shown over a page or a movie, never over our own status screen.
sub drawAnnouncement()
    onScreen = m.movie <> invalid or ((m.mode = "page" or m.mode = "scene") and m.page.loaded)
    if m.ann <> invalid and onScreen then
        m.announcement.visible = true
    else
        m.announcement.visible = false
    end if
    placeWords()
    if m.movie <> invalid and m.bar.visible then drawBar()
end sub

sub endAnnouncement()
    m.annTimer.control = "stop"
    m.ann = invalid
    drawAnnouncement()
end sub

sub clearOverlays()
    hideCaptions()
    endAnnouncement()
end sub

sub hideIdentify()
    m.identify.visible = false
end sub

' ---------------------------------------------------------------- the TV's own remote

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.test <> invalid and key = "back" then
        m.top.removeChild(m.test)
        m.test = invalid
        return true
    end if
    if m.movie <> invalid then
        if key = "play" or key = "OK" then
            if m.video.state = "paused" then m.video.control = "resume" else m.video.control = "pause"
        else if key = "right" or key = "fastforward" then
            jumpTo(movieAt() + 30)
        else if key = "left" or key = "rewind" then
            jumpTo(movieAt() - 30)
        else if key = "back" then
            endMovie("stopped", "")
        else
            return false
        end if
        return true
    end if
    if key = "options" then
        showMenu()
        return true
    end if
    if key = "OK" and (m.link.state = "notfound" or m.link.state = "unreachable") then
        askAddress()
        return true
    end if
    return false
end function

sub showMenu()
    d = CreateObject("roSGNode", "StandardMessageDialog")
    d.title = "Venuebox " + CreateObject("roAppInfo").getVersion()
    line = "Not connected to a box."
    if strOr(m.link.address, "") <> "" then line = "Box: " + strOr(m.link.box, "") + " " + m.link.address
    d.message = [line]
    d.buttons = ["Close", "Type the box's address", "Forget this box and look again", "Screen test"]
    d.observeField("buttonSelected", "onMenu")
    m.top.dialog = d
end sub

sub onMenu()
    picked = m.top.dialog.buttonSelected
    m.top.dialog.close = true
    if picked = 1 then askAddress()
    if picked = 2 then m.box.command = { kind: "forget" }
    if picked = 3 and m.test = invalid then
        m.test = m.top.createChild("ScreenTest")
        onFacts()
    end if
end sub

sub onFacts()
    ' What the box is told about this TV. -1: it won't say when its screensaver starts.
    probe = CreateObject("roSGNode", "Effect")
    now = { "effects": false }
    if probe <> invalid then now["effects"] = probe.supported = true
    if m.top.facts.screensaver >= 0 then now["screensaver"] = m.top.facts.screensaver
    was = m.box.facts
    m.box.facts = now
    if was <> invalid then
        if FormatJson(was) <> FormatJson(now) then
            m.news = now
            if m.page = invalid then sendState("", "off") else sendPageState()
        end if
    end if
    if m.test <> invalid then m.test.facts = m.top.facts
end sub

sub askAddress()
    d = CreateObject("roSGNode", "StandardKeyboardDialog")
    d.title = "The box's address"
    d.message = ["For example 192.168.1.50. It's on the box's Settings page."]
    d.buttons = ["Connect", "Cancel"]
    d.observeField("buttonSelected", "onAddress")
    m.top.dialog = d
end sub

sub onAddress()
    d = m.top.dialog
    if d.buttonSelected = 0 then
        if normalizeAddress(d.text) = "" then
            d.message = ["That isn't an address. It looks like 192.168.1.50."]
            return
        end if
        m.box.command = { kind: "address", address: d.text }
    end if
    d.close = true
end sub
