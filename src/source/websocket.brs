' A small WebSocket client (RFC 6455) over roStreamSocket: text messages, ping/pong, close.
' Roku has none built in. `sock` only needs send, receive and getCountRcvBuf, so tests can
' use a stand-in.

function wsNew(sock as object) as object
    return { sock: sock, stage: "head", buf: wsBytes(2), got: 0, need: 2, op: 0, fin: true, msgOp: 0, text: "", broken: false, heard: false }
end function

function wsBytes(size as integer) as object
    b = CreateObject("roByteArray")
    if size > 0 then b[size - 1] = 0
    return b
end function

sub wsExpect(ws as object, stage as string, size as integer)
    ws.stage = stage
    ws.buf = wsBytes(size)
    ws.got = 0
    ws.need = size
end sub

function wsRequest(host as string, path as string) as string
    key = CreateObject("roByteArray")
    for i = 1 to 16
        key.push(Rnd(256) - 1)
    end for
    n = Chr(13) + Chr(10)
    return "GET " + path + " HTTP/1.1" + n + "Host: " + host + n + "Upgrade: websocket" + n + "Connection: Upgrade" + n + "Sec-WebSocket-Key: " + key.toBase64String() + n + "Sec-WebSocket-Version: 13" + n + n
end function

' A whole frame, masked as every client frame must be.
function wsFrame(op as integer, payload as object) as object
    size = payload.count()
    f = CreateObject("roByteArray")
    f.push(128 + op)
    if size < 126 then
        f.push(128 + size)
    else if size < 65536 then
        f.push(128 + 126)
        f.push(size \ 256)
        f.push(size mod 256)
    else
        f.push(128 + 127)
        for each v in [0, 0, 0, 0, size \ 16777216, (size \ 65536) mod 256, (size \ 256) mod 256, size mod 256]
            f.push(v)
        end for
    end if
    mask = [Rnd(256) - 1, Rnd(256) - 1, Rnd(256) - 1, Rnd(256) - 1]
    for each v in mask
        f.push(v)
    end for
    for i = 0 to size - 1
        a = payload[i]
        k = mask[i mod 4]
        f.push((a or k) - (a and k)) ' BrightScript has no xor
    end for
    return f
end function

function wsSend(ws as object, op as integer, payload as object) as boolean
    f = wsFrame(op, payload)
    sent = 0
    tries = 0
    while sent < f.count()
        n = ws.sock.send(f, sent, f.count() - sent)
        if n > 0 then
            sent = sent + n
        else
            tries = tries + 1
            if tries > 100 then
                ws.broken = true
                return false
            end if
            sleep(20)
        end if
    end while
    return true
end function

function wsSendText(ws as object, text as string) as boolean
    b = CreateObject("roByteArray")
    b.fromAsciiString(text)
    return wsSend(ws, 1, b)
end function

' Reads what has arrived. Returns { kind: "text", text } or { kind: "close", code } once a
' whole one is in, else invalid. Answers pings itself.
function wsRead(ws as object) as object
    while true
        if ws.got < ws.need then
            avail = ws.sock.getCountRcvBuf()
            if avail <= 0 then return invalid
            want = ws.need - ws.got
            if want > avail then want = avail
            n = ws.sock.receive(ws.buf, ws.got, want)
            if n <= 0 then return invalid
            ws.got = ws.got + n
            ws.heard = true
        end if
        if ws.got >= ws.need then
            done = wsStep(ws)
            if done <> invalid then return done
        end if
    end while
end function

function wsStep(ws as object) as object
    b = ws.buf
    if ws.stage = "head" then
        ws.fin = b[0] >= 128
        ws.op = b[0] mod 16
        if b[1] < 126 then
            wsExpect(ws, "payload", b[1])
        else if b[1] = 126 then
            wsExpect(ws, "size", 2)
        else if b[1] = 127 then
            wsExpect(ws, "size", 8)
        else
            return wsBroken(ws) ' a server never masks
        end if
        return invalid
    end if
    if ws.stage = "size" then
        size = 0
        for i = 0 to b.count() - 1
            size = size * 256 + b[i]
            if size > 4194304 then return wsBroken(ws)
        end for
        wsExpect(ws, "payload", size)
        return invalid
    end if

    op = ws.op
    fin = ws.fin
    wsExpect(ws, "head", 2)
    if op = 9 then
        wsSend(ws, 10, b)
    else if op = 8 then
        code = 1005
        if b.count() >= 2 then code = b[0] * 256 + b[1]
        return { kind: "close", code: code }
    else if op <= 2 then
        if op <> 0 then
            ws.msgOp = op
            ws.parts = CreateObject("roByteArray")
        end if
        if ws.parts = invalid then return wsBroken(ws)
        if ws.parts.count() + b.count() > 4194304 then return wsBroken(ws)
        if b.count() > 0 then ws.parts.append(b)
        if fin and ws.msgOp = 1 then
            text = ""
            if ws.parts.count() > 0 then text = ws.parts.toAsciiString()
            ws.parts = invalid
            return { kind: "text", text: text }
        end if
    end if
    return invalid
end function

function wsBroken(ws as object) as object
    ws.broken = true
    return { kind: "close", code: 1002 }
end function
