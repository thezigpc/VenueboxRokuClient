sub init()
    for each id in ["slides", "overlay", "fade", "fadeIn", "slideTimer", "loadTimer", "tick"]
        m[id] = m.top.findNode(id)
    end for
    m.shownFor = CreateObject("roTimespan")
    m.task = invalid
    m.pictures = invalid ' the picture keeper, once a scene has needed it
    m.files = exactKeys() ' link -> file
    m.effects = {}
    probe = CreateObject("roSGNode", "Effect") ' Roku OS 16: corners, borders and blends
    m.can = false
    if probe <> invalid then m.can = probe.supported = true
    m.slideTimer.observeField("fire", "onDue")
    m.loadTimer.observeField("fire", "onLoadTimeout")
    m.tick.observeField("fire", "onTick")
    m.fade.observeField("state", "onFaded")
    forget()
end sub

' Nothing on screen, nothing remembered.
sub forget()
    m.slideTimer.control = "stop"
    m.loadTimer.control = "stop"
    m.fade.control = "stop"
    m.tick.control = "stop"
    m.scene = invalid
    m.next = invalid ' the slide being loaded: { node, pick, posters, live, columns, ready }
    m.waiting = invalid ' a newer document that came while a changed slide was still loading
    m.cur = invalid ' the slide on screen: { index, id }
    m.showing = invalid
    m.order = orderNew(UpTime(0))
    m.live = [] ' countdowns, clocks and progress bars on the slide shown
    m.overLive = [] ' and on the overlay
    m.newOver = invalid ' a changed overlay: it comes up with its slide
    m.keepTime = false ' a changed document: the slide keeps the time it had left
    m.due = false ' the slide on screen has had its time
    m.skips = 0 ' slides passed over in a row, for want of a required picture
    m.force = false ' show the next one even so
    m.blank = CreateObject("roTimespan")
    m.top.slide = -1
    m.top.captions = { w: 0 }
    dropAll(m.slides)
    dropAll(m.overlay)
end sub

sub onUrl()
    if m.task <> invalid then
        m.task.unobserveField("scene")
        m.task.unobserveField("problem")
        m.task.unobserveField("expired")
        m.task.control = "STOP"
        m.task = invalid
    end if
    forget()
    keepPictures([])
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
    m.task.observeField("expired", "onExpired")
    m.task.control = "RUN"
end sub

' The box has been away for longer than this scene may stay up.
sub onExpired()
    forget()
    keepPictures([])
    m.top.problem = "Its app hasn't answered for too long."
    m.top.state = "error"
end sub

' The files to have at hand; an empty list deletes them all.
sub keepPictures(urls as object)
    if m.pictures = invalid then
        if urls.count() = 0 then return
        m.pictures = CreateObject("roSGNode", "PictureTask")
        m.pictures.observeField("files", "onFiles")
        m.pictures.want = { urls: urls, cookie: m.top.cookie }
        m.pictures.control = "RUN"
    else
        m.pictures.want = { urls: urls, cookie: m.top.cookie }
    end if
    if urls.count() = 0 then m.files = exactKeys()
end sub

sub onFiles()
    m.files = exactKeys()
    if m.scene = invalid or m.scene.maxAge = 0 then return
    for each f in m.pictures.files
        m.files[f.url] = f.file
    end for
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
    urls = []
    if m.scene.maxAge > 0 then
        named = exactKeys()
        for each s in m.scene.slides
            for each i in s.items
                if i.kind = "image" and not named.doesExist(i.url) then
                    named[i.url] = true
                    urls.push(i.url)
                end if
            end for
        end for
    end if
    keepPictures(urls)
    if m.newOver <> invalid then m.overlay.removeChild(m.newOver.node)
    m.newOver = build(m.overlay, m.scene.overlay, "")
    orderTake(m.order, m.scene.slides)
    at = -1
    if m.cur <> invalid then at = orderWhere(m.scene.slides, m.cur.id, m.cur.index)
    ' A changed scene is shown at once, from the slide we're on.
    m.keepTime = at >= 0
    m.due = true
    m.skips = 0
    m.force = false
    if at >= 0 then
        m.cur.index = at
        load({ index: at, why: "same" })
    else
        if m.cur <> invalid then m.cur.index = -1
        load(orderPick(m.order, m.scene.slides, -1, UpTime(0)))
    end if
end sub

function shownAt() as integer
    if m.cur = invalid then return -1
    return m.cur.index
end function

' ---------------------------------------------------------------- building a slide

function build(parent as object, items as object, background as string) as object
    node = parent.createChild("Group")
    node.opacity = 0
    made = { node: node, posters: [], live: [], columns: [], fonts: {} }
    if background <> "" then plate(node, 0, 0, 1920, 1080, background)
    for each i in items
        if i.kind = "image" then
            picture(made, i)
        else if i.kind = "rect" then
            panel(node, i)
        else if i.kind = "progress" then
            n = plate(node, i.x, i.y, i.w, i.h, i.track)
            bar = n.createChild("Rectangle")
            bar.height = i.h
            bar.color = i.color
            made.live.push({ item: i, node: bar })
        else if i.kind = "column" then
            column = { y: i.y, gap: i.gap, h: i.h, nodes: [] }
            for each part in i.parts
                n = words(made, node, part)
                n.width = i.w
                n.translation = [i.x, i.y]
                column.nodes.push(n)
            end for
            made.columns.push(column)
        else if i.kind = "grid" then
            grid(made, i)
        else
            n = words(made, node, i)
            if i.w > 0 then n.width = i.w
            if i.h > 0 then n.height = i.h
            n.translation = [i.x, i.y]
            if i.kind <> "text" then made.live.push({ item: i, node: n })
        end if
    end for
    stack(made.columns)
    move(made.live)
    return made
end function

function plate(parent as object, x as float, y as float, w as float, h as float, color as string) as object
    n = parent.createChild("Rectangle")
    n.width = w
    n.height = h
    n.color = color
    n.translation = [x, y]
    return n
end function

' Inter 4.1, the same files as the SDK's preview, so text measures the same in both.
function words(made as object, parent as object, look as object) as object
    n = parent.createChild("Label")
    file = "Regular"
    if look.bold then file = "Bold"
    key = file + look.size.toStr()
    if made.fonts[key] = invalid then
        font = CreateObject("roSGNode", "Font")
        font.uri = "pkg:/fonts/Inter-" + file + ".ttf"
        font.size = look.size
        made.fonts[key] = font
    end if
    n.font = made.fonts[key]
    n.color = look.color
    n.horizAlign = look.align
    n.wrap = look.lines > 1
    n.maxLines = look.lines
    n.text = look.text
    return n
end function

sub picture(made as object, i as object)
    n = made.node.createChild("Poster")
    n.loadWidth = i.w ' decode no bigger than it's drawn: memory is small
    n.loadHeight = i.h
    n.loadDisplayMode = i.fit
    n.width = i.w
    n.height = i.h
    n.translation = [i.x, i.y]
    if i.radius > 0 and m.can then
        n.shaderCompatible = true ' must come before the link
        n.effect = effectFor(i.radius, 0, "", "", "")
    end if
    n.observeField("loadStatus", "onPoster")
    n.setHttpAgent(agentFor(i.url))
    p = { node: n, url: i.url, kept: m.files.doesExist(i.url), required: i.required }
    made.posters.push(p)
    if p.kept then n.uri = m.files[i.url] else n.uri = i.url
end sub

' A rect. Roku draws a border outside the rect; the contract wants it inside the edge.
sub panel(parent as object, i as object)
    e = i.edge
    if e > 0 and (i.w <= 2 * e or i.h <= 2 * e) then
        plate(parent, i.x, i.y, i.w, i.h, i.edgeColor) ' all border
    else if m.can and (e > 0 or i.radius > 0 or i.colorTo <> "") then
        n = plate(parent, i.x + e, i.y + e, i.w - 2 * e, i.h - 2 * e, i.color)
        inner = i.radius - e
        if inner < 0 then inner = 0
        edgeColor = ""
        if e > 0 then edgeColor = i.edgeColor
        n.effect = effectFor(inner, e, edgeColor, i.color, i.colorTo)
    else
        plate(parent, i.x, i.y, i.w, i.h, i.color)
        if e > 0 then
            plate(parent, i.x, i.y, i.w, e, i.edgeColor)
            plate(parent, i.x, i.y + i.h - e, i.w, e, i.edgeColor)
            plate(parent, i.x, i.y + e, e, i.h - 2 * e, i.edgeColor)
            plate(parent, i.x + i.w - e, i.y + e, e, i.h - 2 * e, i.edgeColor)
        end if
    end if
end sub

' One Effect node serves everything on a scene that looks the same.
function effectFor(radius as integer, edge as integer, edgeColor as string, color as string, colorTo as string) as object
    key = radius.toStr() + "/" + edge.toStr() + "/" + edgeColor
    if colorTo <> "" then key = key + "/" + color + "/" + colorTo
    if m.effects[key] <> invalid then return m.effects[key]
    if m.effects.count() > 200 then m.effects = {}
    fx = CreateObject("roSGNode", "Effect")
    if radius > 0 then fx.borderRadius = [radius * 1.0]
    if edge > 0 then
        fx.borderWidth = edge * 1.0
        fx.borderColor = edgeColor
    end if
    if colorTo <> "" then
        fx.gradientStyle = "linear"
        fx.gradientAngle = 180.0 ' top to bottom
        fx.gradientColors = [color, colorTo]
    end if
    m.effects[key] = fx
    return fx
end function

sub grid(made as object, g as object)
    w = (g.w - g.gap * (g.cols - 1)) / g.cols
    h = (g.h - g.gap * (g.rows - 1)) / g.rows
    if w < 1 or h < 1 then return
    radius = g.radius
    if radius > w / 2 then radius = Int(w / 2)
    if radius > h / 2 then radius = Int(h / 2)
    for n = 0 to g.cells.count() - 1
        c = g.cells[n]
        if c <> invalid then
            x = g.x + (n mod g.cols) * (w + g.gap)
            y = g.y + (n \ g.cols) * (h + g.gap)
            if c.fill <> "" then
                back = plate(made.node, x, y, w, h, c.fill)
                if radius > 0 and m.can then back.effect = effectFor(radius, 0, "", "", "")
            end if
            if c.text <> "" then
                l = words(made, made.node, { text: c.text, size: g.size, bold: c.bold, color: c.color, align: g.align, lines: 1 })
                l.width = w
                l.height = h
                l.vertAlign = "center"
                l.translation = [x, y]
            end if
        end if
    end for
end sub

' Puts a column's texts under each other, each as tall as the lines it really takes.
sub stack(columns as object)
    for each c in columns
        y = 0
        fits = true
        for each n in c.nodes
            tall = n.boundingRect().height
            if c.h > 0 and y + tall > c.h then fits = false
            n.visible = fits
            n.translation = [n.translation[0], c.y + y]
            y = y + tall + c.gap
        end for
    end for
end sub

' Countdowns, clocks and progress bars, at where they are now.
sub move(live as object)
    passed = UpTime(0) - m.scene.at
    for each l in live
        if l.item.kind = "progress" then
            l.node.width = l.item.w * progressShare(l.item, passed)
        else
            if l.item.kind = "clock" then text = clockText(l.item, passed) else text = countdownText(l.item, passed)
            if l.node.text <> text then l.node.text = text
        end if
    end for
end sub

sub onTick()
    move(m.overLive)
    move(m.live)
end sub

sub load(pick as object)
    if m.next <> invalid then m.slides.removeChild(m.next.node)
    s = m.scene.slides[pick.index]
    m.next = build(m.slides, s.items, s.background)
    m.next.pick = pick
    m.next.ready = false
    m.loadTimer.control = "stop"
    m.loadTimer.control = "start"
    onPoster()
end sub

sub onPoster()
    if m.next = invalid or m.next.ready then return
    busy = false
    for each p in m.next.posters
        if p.node.loadStatus = "failed" and p.kept then
            ' Roku let go of the file: back to the link, and fetch it for next time.
            p.kept = false
            m.files.delete(p.url)
            m.pictures.lost = p.url
            p.node.uri = p.url
            busy = true
        else if p.node.loadStatus <> "ready" and p.node.loadStatus <> "failed" then
            busy = true
        end if
    end for
    if not busy then settle()
end sub

' One slow picture mustn't stop the show.
sub onLoadTimeout()
    if m.next <> invalid and not m.next.ready then settle()
end sub

' The slide being loaded has all it's going to get.
sub settle()
    m.loadTimer.control = "stop"
    bad = false
    for each p in m.next.posters
        if p.required and p.node.loadStatus <> "ready" then bad = true
    end for
    if bad and not m.force then
        passOver()
        return
    end if
    m.next.ready = true
    if m.due then present()
end sub

' A required picture is missing: try the slide after it. When all have failed, or nothing has
' been on screen for a while, the next one is shown with the gap: never a blank screen.
sub passOver()
    pick = m.next.pick
    orderDid(m.order, m.scene.slides, pick, UpTime(0), false)
    m.skips = m.skips + 1
    m.force = m.skips >= m.scene.slides.count() or (m.cur = invalid and m.blank.totalSeconds() > 10)
    shown = shownAt()
    if pick.why = "same" then shown = -1
    m.keepTime = false
    after = orderPick(m.order, m.scene.slides, shown, UpTime(0))
    if after = invalid then ' the one on screen is all there is
        m.slides.removeChild(m.next.node)
        m.next = invalid
        m.force = false
        m.skips = 0
        if m.due then later(1)
    else
        load(after)
    end if
end sub

sub later(secs as float)
    m.slideTimer.control = "stop"
    m.slideTimer.duration = secs
    m.slideTimer.control = "start"
end sub

' The slide on screen has had its time. What follows was guessed when it came up, so look again.
sub onDue()
    m.due = true
    pick = orderPick(m.order, m.scene.slides, shownAt(), UpTime(0))
    if pick = invalid then
        later(1) ' it stays until something is waiting
    else if m.next = invalid then
        load(pick)
    else if m.next.pick.index <> pick.index or m.next.pick.why <> pick.why then
        load(pick)
    else if m.next.ready then
        present()
    end if
end sub

' ---------------------------------------------------------------- showing it

sub present()
    if m.fade.state = "running" then m.fade.control = "finish"
    shown = m.next
    m.next = invalid
    m.due = false
    m.force = false
    m.skips = 0
    slides = m.scene.slides
    s = slides[shown.pick.index]
    changed = m.keepTime
    m.keepTime = false
    first = m.showing = invalid
    news = m.newOver <> invalid
    orderDid(m.order, slides, shown.pick, UpTime(0), true)
    m.cur = { index: shown.pick.index, id: s.id }
    if news then
        while m.overlay.getChildCount() > 1
            m.overlay.removeChildIndex(0)
        end while
        m.newOver.node.opacity = 1
        m.overLive = m.newOver.live
        stack(m.newOver.columns)
        m.newOver = invalid
        m.top.captions = m.scene.captions
    end if
    m.overlay.visible = s.overlay
    stack(shown.columns) ' again: a font may have come in since
    m.live = shown.live
    m.tick.control = "stop"
    if m.live.count() + m.overLive.count() > 0 then m.tick.control = "start"
    onTick()
    m.top.slide = shown.pick.index
    shown.node.id = "slide" + shown.pick.index.toStr()
    m.showing = shown.node
    fades = s.fade
    m.fade.duration = 0.6
    if news then
        fades = m.scene.changeFades
        m.fade.duration = 0.25
    end if
    if fades and not first then
        m.fadeIn.fieldToInterp = shown.node.id + ".opacity"
        m.fade.control = "start"
    else
        shown.node.opacity = 1
        dropOlder()
    end if
    m.top.state = "playing"
    if slides.count() > 1 then
        secs = s.seconds
        if changed then
            secs = secs - m.shownFor.totalMilliseconds() / 1000
            if secs < 0.5 then secs = 0.5
        else
            m.shownFor.mark()
        end if
        later(secs)
        if m.waiting = invalid then
            after = orderPick(m.order, slides, m.cur.index, UpTime(0) + secs)
            if after <> invalid then load(after)
        end if
    else
        m.slideTimer.control = "stop"
        if not changed then m.shownFor.mark()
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
