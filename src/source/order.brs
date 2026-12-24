' Which slide comes next (GameBroker/docs/NATIVE-CLIENTS.md, "The order of slides"). No nodes
' and no clock of its own, so test/unit.brs can check every rule. `now` is in seconds.

function orderNew(now as float) as object
    ' turn: place in the rotation of the last slide shown by turn, turnId: its id.
    ' rest: an "every" slide was last, so a rotation slide must come before another one.
    return { turn: -1, turnId: "", seen: exactKeys(), waiting: [], last: exactKeys(), began: now, fresh: true, rest: false, jumped: "" }
end function

' An associative array that tells "a" from "A", as ids and links do.
function exactKeys() as object
    aa = {}
    aa.setModeCaseSensitive()
    return aa
end function

function rotationOf(slides as object) as object
    r = []
    for i = 0 to slides.count() - 1
        if slides[i].every = 0 then r.push(i)
    end for
    return r
end function

function slideById(slides as object, id as string) as integer
    if id <> "" then
        for i = 0 to slides.count() - 1
            if slides[i].id = id then return i
        end for
    end if
    return -1
end function

' A new or changed document.
sub orderTake(o as object, slides as object)
    seen = exactKeys()
    last = exactKeys()
    for each s in slides
        if s.id <> "" then
            if o.seen.doesExist(s.id) then
                seen[s.id] = true
            else if s.jumps then
                seen[s.id] = true
                if not o.fresh then o.waiting.push(s.id)
            end if
            if o.last.doesExist(s.id) then last[s.id] = o.last[s.id]
        end if
    end for
    o.seen = seen
    o.last = last
    waiting = []
    for each id in o.waiting
        if slideById(slides, id) >= 0 then waiting.push(id)
    end for
    o.waiting = waiting
    o.fresh = false
    ' The rotation goes on from the same slide, wherever it is now.
    r = rotationOf(slides)
    if o.turnId <> "" then
        at = -1
        for i = 0 to r.count() - 1
            if slides[r[i]].id = o.turnId then at = i
        end for
        if at >= 0 then
            o.turn = at
        else
            o.turn = o.turn - 1 ' it's gone: the one that took its place is next
            o.turnId = ""
        end if
    end if
    if o.turn >= r.count() then o.turn = -1
end sub

' Where the slide on screen is in a changed document, or -1.
function orderWhere(slides as object, id as string, index as integer) as integer
    if id <> "" then return slideById(slides, id)
    if index >= 0 and index < slides.count() then
        if slides[index].id = "" then return index
    end if
    return -1
end function

' What to show after slide `shown` (-1: nothing on screen). Invalid: it stays.
function orderPick(o as object, slides as object, shown as integer, now as float) as object
    if o.waiting.count() > 0 then return { index: slideById(slides, o.waiting[0]), why: "next" }
    if not o.rest then
        best = -1
        most = 0
        for i = 0 to slides.count() - 1
            s = slides[i]
            if s.every > 0 then
                since = o.began
                if o.last.doesExist(s.id) then since = o.last[s.id]
                over = now - since - s.every * 60
                if over >= 0 and (best < 0 or over > most) then
                    best = i
                    most = over
                end if
            end if
        end for
        if best >= 0 then return { index: best, why: "every" }
    end if
    r = rotationOf(slides)
    n = r.count()
    if n = 1 and r[0] = shown then return invalid
    k = (o.turn + 1) mod n
    if n > 1 and o.jumped <> "" and slides[r[k]].id = o.jumped then k = (k + 1) mod n
    return { index: r[k], why: "turn", turn: k }
end function

' A pick came up (or, with shown = false, had to be passed over).
sub orderDid(o as object, slides as object, pick as object, now as float, shown as boolean)
    id = slides[pick.index].id
    if pick.why = "next" then
        o.waiting.shift()
        if shown then o.jumped = id
    else if pick.why = "every" then
        o.last[id] = now
    else if pick.why = "turn" then
        o.turn = pick.turn
        o.turnId = id
        o.jumped = ""
    end if
    if shown and pick.why <> "same" then o.rest = pick.why = "every"
end sub
