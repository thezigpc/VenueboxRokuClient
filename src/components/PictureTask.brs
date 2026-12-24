sub init()
    m.top.functionName = "keepFiles"
end sub

' cachefs: doesn't count as the app's memory, but Roku may delete from it at any time. So a
' file is never relied on: SceneView goes back to the link, and says so in `lost`.
sub keepFiles()
    m.fs = CreateObject("roFileSystem")
    m.dir = "cachefs:/scene/"
    m.fs.createDirectory(m.dir)
    for each name in m.fs.getDirectoryListing(m.dir) ' from an earlier run
        m.fs.delete(m.dir + name)
    end for
    m.port = CreateObject("roMessagePort")
    m.top.observeField("want", m.port)
    m.top.observeField("lost", m.port)
    m.have = exactKeys() ' link -> { file, size }
    m.failed = exactKeys() ' link -> when
    m.want = { urls: [], cookie: invalid }
    m.full = false
    m.count = 0
    news(m.top.want)
    while true
        url = nextPicture()
        pause = 5000
        if url <> "" then pause = 1
        msg = wait(pause, m.port)
        if type(msg) = "roSGNodeEvent" then
            if msg.getField() = "want" then
                news(msg.getData())
            else
                drop(msg.getData())
            end if
        else if url <> "" then
            fetch(url)
        end if
    end while
end sub

sub news(want as dynamic)
    if want = invalid then return
    m.want = want
    m.full = false
    named = exactKeys()
    for each url in want.urls
        named[url] = true
    end for
    for each url in m.have.keys()
        if not named.doesExist(url) then drop(url)
    end for
    m.failed = exactKeys()
    publish()
end sub

sub drop(url as string)
    if not m.have.doesExist(url) then return
    m.fs.delete(m.have[url].file)
    m.have.delete(url)
end sub

function nextPicture() as string
    if m.full then return ""
    for each url in m.want.urls
        if not m.have.doesExist(url) then
            if not m.failed.doesExist(url) then return url
            if UpTime(0) - m.failed[url] > 60 then return url
        end if
    end for
    return ""
end function

sub fetch(url as string)
    port = CreateObject("roMessagePort") ' its own: news waits its turn on the other one
    m.count = m.count + 1
    file = m.dir + m.count.toStr() + pictureEnding(url)
    x = CreateObject("roUrlTransfer")
    x.setUrl(url)
    x.setCertificatesFile("common:/certs/ca-bundle.crt")
    x.initClientCertificates()
    x.setMessagePort(port)
    cookie = m.want.cookie
    if cookie <> invalid and cookie.header <> "" and cookie.origin = originOf(url) then x.addHeader("Cookie", cookie.header)
    x.asyncGetToFile(file)
    msg = wait(15000, port)
    ok = false
    if type(msg) = "roUrlEvent" then ok = msg.getResponseCode() = 200 else x.asyncCancel()
    size = 0
    if ok then
        about = m.fs.stat(file)
        if about <> invalid and about.size <> invalid then size = about.size
    end if
    if size = 0 then
        m.fs.delete(file)
        m.failed[url] = UpTime(0)
        return
    end if
    total = size
    for each u in m.have
        total = total + m.have[u].size
    end for
    if total > 20971520 then ' 20 MB: the rest come from their links, as before
        m.fs.delete(file)
        m.full = true
        return
    end if
    m.have[url] = { file: file, size: size }
    publish()
end sub

function pictureEnding(url as string) as string
    path = LCase(url)
    q = Instr(1, path, "?")
    if q > 0 then path = Left(path, q - 1)
    for each e in [".png", ".jpg", ".jpeg", ".webp"]
        if Right(path, Len(e)) = e then return e
    end for
    return ""
end function

sub publish()
    out = []
    for each url in m.have
        out.push({ url: url, file: m.have[url].file })
    end for
    m.top.files = out
end sub
