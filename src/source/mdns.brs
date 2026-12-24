' Finds boxes on the LAN: one DNS-SD question for _venuebox._tcp.local, sent from an ordinary
' UDP port. The box answers such a "legacy unicast" question straight back to us, so there is
' no need to join the multicast group. (GameBroker: apps/broker/src/venuebox/advertise.ts)

function mdnsQuery(id as integer) as object
    b = CreateObject("roByteArray")
    for each v in [id \ 256, id mod 256, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]
        b.push(v)
    end for
    for each part in ["_venuebox", "_tcp", "local"]
        b.push(Len(part))
        for i = 1 to Len(part)
            b.push(Asc(Mid(part, i, 1)))
        end for
    end for
    for each v in [0, 0, 12, 0, 1] ' end of name, PTR, IN
        b.push(v)
    end for
    return b
end function

function u16(b as object, at as integer) as integer
    if at + 1 >= b.count() then return 0
    return b[at] * 256 + b[at + 1]
end function

function bytesText(b as object, from as integer, size as integer) as string
    part = CreateObject("roByteArray")
    last = from + size - 1
    if last >= b.count() then last = b.count() - 1
    for i = from to last
        part.push(b[i])
    end for
    if part.count() = 0 then return ""
    return part.toAsciiString()
end function

' A DNS name (compression pointers followed) and the offset just after it.
function dnsName(b as object, start as integer) as object
    at = start
    after = -1
    name = ""
    hops = 0
    while at < b.count()
        size = b[at]
        if size = 0 then
            at = at + 1
            exit while
        else if size >= 192 then
            if after < 0 then after = at + 2
            hops = hops + 1
            if hops > 10 then exit while
            at = u16(b, at) - 49152
        else
            if name <> "" then name = name + "."
            name = name + bytesText(b, at + 1, size)
            at = at + 1 + size
        end if
    end while
    if after < 0 then after = at
    return { name: name, after: after }
end function

' A box from an answer: { id, name, port, addresses }, or invalid when it isn't one.
function mdnsParse(b as object) as object
    if b.count() < 12 or b[2] < 128 then return invalid
    at = 12
    for i = 1 to u16(b, 4)
        at = dnsName(b, at).after + 4
    end for
    unit = { id: "", name: "", port: 0, addresses: [] }
    ours = false
    for i = 1 to u16(b, 6) + u16(b, 8) + u16(b, 10)
        if at >= b.count() then exit for
        n = dnsName(b, at)
        kind = u16(b, n.after)
        size = u16(b, n.after + 8)
        data = n.after + 10
        if data + size > b.count() then exit for
        if Instr(1, LCase(n.name), "_venuebox._tcp") > 0 then ours = true
        if kind = 33 and ours then
            unit.port = u16(b, data + 4)
        else if kind = 16 and ours then
            p = data
            while p < data + size
                pair = bytesText(b, p + 1, b[p])
                if Left(pair, 3) = "id=" then unit.id = Mid(pair, 4)
                if Left(pair, 5) = "name=" then unit.name = Mid(pair, 6)
                p = p + 1 + b[p]
            end while
        else if kind = 1 and size = 4 then
            unit.addresses.push(b[data].toStr() + "." + b[data + 1].toStr() + "." + b[data + 2].toStr() + "." + b[data + 3].toStr())
        end if
        at = data + size
    end for
    if not ours or unit.port = 0 or unit.addresses.count() = 0 then return invalid
    if unit.name = "" then unit.name = "Venuebox"
    return unit
end function

' The box's address closest to ours (the most leading numbers in common): a box can be on several LANs.
function nearestAddress(addresses as object, mine as object) as string
    best = addresses[0]
    bestScore = -1
    for each a in addresses
        for each own in mine
            pa = a.tokenize(".")
            po = own.tokenize(".")
            score = 0
            for i = 0 to 3
                if i >= pa.count() or i >= po.count() then exit for
                if pa[i] <> po[i] then exit for
                score = score + 1
            end for
            if score > bestScore then
                best = a
                bestScore = score
            end if
        end for
    end for
    return best
end function
