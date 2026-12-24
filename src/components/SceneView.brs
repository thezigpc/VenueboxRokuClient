sub init()
    for each id in ["slides", "overlay", "fade", "fadeIn", "slideTimer", "loadTimer", "tick"]
        m[id] = m.top.findNode(id)
    end for
    m.scene = invalid
    m.next = invalid ' the slide being loaded: { node, index, posters, live, ready }
    m.waiting = invalid ' a newer document that came while a changed slide was still loading
    m.live = [] ' countdowns and progress bars on the slide shown
    m.overLive = [] ' and on the overlay
    m.shownFor = CreateObject("roTimespan")
    m.keepTime = false ' a changed document: the slide keeps the time it had left
    m.due = false ' the slide on screen has had its time
    m.task = invalid
    m.slideTimer.observeField("fire", "onDue")
    m.loadTimer.observeField("fire", "onLoadTimeout")
    m.tick.observeField("fire", "onTick")
    m.fade.observeField("state", "onFaded")
end sub

sub onUrl()
    if m.task <> invalid then
        m.task.unobserveField("scene")
        m.task.unobserveField("problem")
        m.task.control = "STOP"
        m.task = invalid
    end if
    m.slideTimer.control = "stop"
    m.loadTimer.control = "stop"
    m.fade.control = "stop"
    m.tick.control = "stop"
    m.scene = invalid
    m.next = invalid
    m.waiting = invalid
    m.keepTime = false
    m.live = []
    m.overLive = []
    m.top.slide = -1
    dropAll(m.slides)
    dropAll(m.overlay)
    if m.top.url = "" then
        m.top.state = ""
        return
    end if
    m.top.state = "loading"
    m.task = CreateObject("roSGNode", "SceneTask")
    m.task.url = m.top.url
    m.task.cookie = m.top.cookie
    m.task.observeField("scene", "onScene")
    m.task.observeField("problem", "onProblem")
    m.task.control = "RUN"
end sub

' A renewed cookie: the page stays as it is.
sub onCookie()
    if m.task <> invalid then m.task.cookie = m.top.cookie
end sub

sub onPoke()
    if m.task <> invalid then m.task.poke = true
end sub

' Each picture gets its own agent, so the cookie can't reach another origin.
function agentFor(url as string) as object
    agent = CreateObject("roHttpAgent")
    agent.setCertificatesFile("common:/certs/ca-bundle.crt")
    agent.initClientCertificates()
    cookie = m.top.cookie
    if cookie <> invalid and cookie.header <> "" and cookie.origin = originOf(url) then agent.addHeader("Cookie", cookie.header)
    return agent
end function

sub dropAll(group as object)
    group.removeChildrenIndex(group.getChildCount(), 0)
end sub

sub onProblem()
    if m.scene <> invalid then return
    m.top.problem = m.task.problem
    m.top.state = "error"
end sub

sub onScene()
    m.waiting = m.task.scene
    ' Quick changes mustn't keep starting over: let the slide being loaded come up first.
    if m.next <> invalid and m.due and not m.next.ready then return
    useScene()
end sub

sub useScene()
    m.scene = m.waiting
    m.waiting = invalid
    dropAll(m.overlay)
    over = build(m.scene.overlay, "")
    m.overLive = over.live
    m.overlay.appendChild(over.node)
    m.keepTime = m.top.slide >= 0
    ' A changed scene is shown at once, from the slide we're on.
    at = m.top.slide
    if at < 0 or at >= m.scene.slides.count() then
        at = 0
        m.keepTime = false
    end if
    m.due = true
    load(at)
end sub

' ---------------------------------------------------------------- building a slide

function build(items as object, background as string) as object
    node = CreateObject("roSGNode", "Group")
    posters = []
    live = []
    if background <> "" then
        r = node.createChild("Rectangle")
        r.width = 1920
        r.height = 1080
        r.color = background
    end if
    for each i in items
        if i.kind = "image" then
            n = node.createChild("Poster")
            n.loadWidth = i.w ' decode no bigger than it's drawn: memory is small
            n.loadHeight = i.h
            n.loadDisplayMode = i.fit
            n.width = i.w
            n.height = i.h
            n.observeField("loadStatus", "onPoster")
            n.setHttpAgent(agentFor(i.url))
            n.uri = i.url
            posters.push(n)
        else if i.kind = "rect" then
            n = node.createChild("Rectangle")
            n.width = i.w
            n.height = i.h
            n.color = i.color
        else if i.kind = "progress" then
            n = node.createChild("Rectangle")
            n.width = i.w
            n.height = i.h
            n.color = i.track
            bar = n.createChild("Rectangle")
            bar.height = i.h
            bar.color = i.color
            live.push({ item: i, node: bar })
        else
            n = node.createChild("Label")
            ' Inter 4.1, the same files as the SDK's preview, so text measures the same in both.
            font = CreateObject("roSGNode", "Font")
            font.uri = "pkg:/fonts/Inter-Regular.ttf"
            if i.bold then font.uri = "pkg:/fonts/Inter-Bold.ttf"
            font.size = i.size
            n.font = font
            n.color = i.color
            if i.w > 0 then n.width = i.w
            if i.h > 0 then n.height = i.h
            n.horizAlign = i.align
            n.wrap = i.lines > 1
            n.maxLines = i.lines
            n.text = i.text
            if i.kind = "countdown" then live.push({ item: i, node: n })
        end if
        n.translation = [i.x, i.y]
    end for
    move(live)
    return { node: node, posters: posters, live: live }
end function

' Countdowns and progress bars, at where they are now.
sub move(live as object)
    passed = UpTime(0) - m.scene.at
    for each l in live
        if l.item.kind = "countdown" then
            text = countdownText(l.item, passed)
            if l.node.text <> text then l.node.text = text
        else
            l.node.width = l.item.w * progressShare(l.item, passed)
        end if
    end for
end sub

sub onTick()
    move(m.overLive)
    move(m.live)
end sub

sub load(index as integer)
    if m.next <> invalid then m.slides.removeChild(m.next.node)
    s = m.scene.slides[index]
    made = build(s.items, s.background)
    made.node.opacity = 0
    m.next = { node: made.node, index: index, posters: made.posters, live: made.live, ready: false }
    m.slides.appendChild(made.node)
    m.loadTimer.control = "stop"
    m.loadTimer.control = "start"
    onPoster()
end sub

sub onPoster()
    if m.next = invalid or m.next.ready then return
    for each p in m.next.posters
        if p.loadStatus <> "ready" and p.loadStatus <> "failed" then return
    end for
    m.next.ready = true
    m.loadTimer.control = "stop"
    if m.due then present()
end sub

' One slow picture mustn't stop the show.
sub onLoadTimeout()
    if m.next = invalid then return
    m.next.ready = true
    if m.due then present()
end sub

sub onDue()
    m.due = true
    if m.next <> invalid and m.next.ready then present()
end sub

' ---------------------------------------------------------------- showing it

sub present()
    if m.fade.state = "running" then m.fade.control = "finish"
    shown = m.next
    m.next = invalid
    m.due = false
    changed = m.keepTime
    m.keepTime = false
    first = m.top.slide < 0
    m.live = shown.live
    m.tick.control = "stop"
    if m.live.count() + m.overLive.count() > 0 then m.tick.control = "start"
    onTick()
    m.top.slide = shown.index
    shown.node.id = "slide" + shown.index.toStr()
    m.showing = shown.node
    if m.scene.fade and not first and not changed then ' news shows at once
        m.fadeIn.fieldToInterp = shown.node.id + ".opacity"
        m.fade.control = "start"
    else
        shown.node.opacity = 1
        dropOlder()
    end if
    m.top.state = "playing"
    if m.scene.slides.count() > 1 then
        secs = m.scene.slides[shown.index].seconds
        if changed then
            secs = secs - m.shownFor.totalMilliseconds() / 1000
            if secs < 0.5 then secs = 0.5
        else
            m.shownFor.mark()
        end if
        m.slideTimer.control = "stop"
        m.slideTimer.duration = secs
        m.slideTimer.control = "start"
        if m.waiting = invalid then load((shown.index + 1) mod m.scene.slides.count())
    end if
    if m.waiting <> invalid then useScene()
end sub

sub onFaded()
    if m.fade.state <> "stopped" or m.showing = invalid then return
    m.showing.opacity = 1
    dropOlder()
end sub

' Lets go of every slide behind the one on screen.
sub dropOlder()
    while m.slides.getChildCount() > 0
        if m.slides.getChild(0).isSameNode(m.showing) then return
        m.slides.removeChildIndex(0)
    end while
end sub
