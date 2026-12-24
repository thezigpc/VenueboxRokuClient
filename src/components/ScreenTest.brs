sub init()
    m.stage = m.top.findNode("stage")
    m.beat = m.top.findNode("beat")
    m.beat.observeField("fire", "onBeat")
    m.built = false
end sub

sub onFacts()
    if not m.built then
        m.built = true
        build()
        m.beat.control = "start"
    end if
    report()
end sub

sub build()
    words("Screen test: take a photo of this page", 60, 30, 44, true, "0xF2B33DFF")
    m.can = false
    probe = CreateObject("roSGNode", "Effect") ' Roku OS 16.0 and later
    if probe <> invalid then m.can = probe.supported = true

    ' Corners, borders and blends. The thin red frame is where each one should end.
    shape("round 24", 0, { borderRadius: [24.0] }, false)
    shape("circle", 1, { borderRadius: [100.0] }, false)
    shape("border 8", 2, { borderRadius: [24.0], borderWidth: 8.0, borderColor: "0xFFFFFFFF" }, false)
    shape("blend, red to blue", 3, { gradientStyle: "linear", gradientColors: ["0xFF0000FF", "0x0000FFFF"], gradientAngle: 180.0 }, false)
    shape("all three", 4, { borderRadius: [24.0], borderWidth: 8.0, borderColor: "0xFFFFFFFF", gradientStyle: "linear", gradientColors: ["0xFF0000FF", "0x0000FFFF"], gradientAngle: 180.0 }, false)
    shape("picture, round 24", 5, { borderRadius: [24.0] }, true)

    ' A line that follows a title of one or two lines.
    m.columns = []
    column("One line", 60)
    column("This title needs two lines", 500)

    ' A bingo board: 5 x 16, one Effect shared by every cell.
    clock = CreateObject("roTimespan")
    m.cells = []
    round = invalid
    if m.can then
        round = CreateObject("roSGNode", "Effect")
        round.borderRadius = [8.0]
    end if
    for i = 0 to 79
        cell = m.stage.createChild("Rectangle")
        cell.width = 106
        cell.height = 56
        cell.color = "0xFFFFFF24"
        cell.translation = [60 + (i mod 16) * 112, 620 + (i \ 16) * 62]
        if round <> invalid then cell.effect = round
        n = (i \ 16) * 15 + (i mod 16)
        text = n.toStr()
        if i mod 16 = 0 then text = Mid("BINGO", i \ 16 + 1, 1)
        label = cell.createChild("Label")
        label.font = face(34, true)
        label.width = 106
        label.height = 56
        label.horizAlign = "center"
        label.vertAlign = "center"
        label.color = "0xF4F6FFFF"
        label.text = text
        m.cells.push({ cell: cell, label: label })
    end for
    m.gridMs = clock.totalMilliseconds()
    m.changeMs = 0
    m.ball = -1
    m.kept = keptFile()
    m.facts = words("", 980, 335, 27, false, "0xF4F6FFFF")
    m.facts.width = 880
    m.facts.wrap = true
    m.facts.lineSpacing = 4
end sub

function face(size as integer, bold as boolean) as object
    font = CreateObject("roSGNode", "Font")
    font.uri = "pkg:/fonts/Inter-Regular.ttf"
    if bold then font.uri = "pkg:/fonts/Inter-Bold.ttf"
    font.size = size
    return font
end function

function words(text as string, x as integer, y as integer, size as integer, bold as boolean, color as string) as object
    label = m.stage.createChild("Label")
    label.font = face(size, bold)
    label.color = color
    label.translation = [x, y]
    label.text = text
    return label
end function

sub shape(name as string, at as integer, looks as object, picture as boolean)
    x = 60 + at * 300
    edge = m.stage.createChild("Rectangle")
    edge.translation = [x - 2, 108]
    edge.width = 204
    edge.height = 164
    if name = "circle" then
        edge.height = 204
        edge.translation = [x - 2, 88]
    end if
    edge.color = "0xFF000060"
    if picture then
        part = m.stage.createChild("Poster")
        part.setField("shaderCompatible", true) ' must come before the link
        part.loadDisplayMode = "scaleToZoom"
        part.loadWidth = 200
        part.loadHeight = 160
    else
        part = m.stage.createChild("Rectangle")
        part.color = "0xF2B33DFF"
    end if
    part.width = 200
    part.height = edge.height - 4
    part.translation = [x, edge.translation[1] + 2]
    if m.can then
        effect = CreateObject("roSGNode", "Effect")
        effect.setFields(looks)
        part.effect = effect
    end if
    if picture then part.uri = "pkg:/images/splash_fhd.png"
    words(name, x, 294, 24, false, "0xB9C0DAFF")
end sub

sub column(text as string, x as integer)
    title = words(text, x, 370, 46, true, "0xF4F6FFFF")
    title.width = 400
    title.wrap = true
    title.maxLines = 2
    under = words("This line follows the title", x, 0, 28, false, "0xF2B33DFF")
    height = title.boundingRect().height
    under.translation = [x, 370 + height + 8]
    m.columns.push({ title: title, first: height })
end sub

' Is a file kept in cachefs: still there after the app, or the TV, restarted?
function keptFile() as string
    path = "cachefs:/screentest.txt"
    now = CreateObject("roDateTime").asSeconds()
    was = ReadAsciiFile(path)
    if was <> "" then return "found, written " + ((now - was.toInt()) \ 60).toStr() + " min ago"
    if WriteAsciiFile(path, now.toStr()) then return "none yet, written now"
    return "can't be written"
end function

' Moves one marked number along each second, as a new ball would.
sub onBeat()
    clock = CreateObject("roTimespan")
    if m.ball >= 0 then
        m.cells[m.ball].cell.color = "0xFFFFFF24"
        m.cells[m.ball].label.color = "0xF4F6FFFF"
    end if
    m.ball = (m.ball + 1) mod 80
    m.cells[m.ball].cell.color = "0xF2B33DFF"
    m.cells[m.ball].label.color = "0x000000FF"
    m.changeMs = clock.totalMilliseconds()
    report()
end sub

sub report()
    info = CreateObject("roDeviceInfo")
    os = info.getOSVersion()
    draws = info.getUIResolution()
    effects = "no"
    if m.can then effects = "yes"
    saver = "unknown"
    if m.top.facts.screensaver > 0 then saver = m.top.facts.screensaver.toStr() + " min"
    if m.top.facts.screensaver = 0 then saver = "off"
    heights = ""
    for each c in m.columns
        heights = heights + " " + Int(c.first).toStr() + ">" + Int(c.title.boundingRect().height).toStr()
    end for
    text = info.getModel() + ", Roku OS " + os.major + "." + os.minor + "." + os.revision + ", draws at " + draws.width.toStr() + "x" + draws.height.toStr()
    text = text + Chr(10) + "Corners and blends: " + effects + ".  Screensaver: " + saver
    text = text + Chr(10) + "Title heights (first > now):" + heights
    text = text + Chr(10) + "Board: built in " + m.gridMs.toStr() + " ms, one ball " + m.changeMs.toStr() + " ms"
    text = text + Chr(10) + "Kept file: " + m.kept
    text = text + Chr(10) + "Started again while open: " + m.top.facts.launches.toStr() + " times"
    if m.facts.text <> text then m.facts.text = text
end sub
