// The simulator's worker entry, with one fix for Windows. brs-node runs real sockets in a
// helper process and sends it commands over stdin, but the BrightScript thread never yields,
// so Node never finishes the first pipe write and holds back every later one: a socket can
// connect but not send. Here each write goes straight to the pipe instead of queueing.
const cp = require("node:child_process");
const { WriteWrap } = process.binding("stream_wrap");
const spawn = cp.spawn;
cp.spawn = function (...args) {
  const child = spawn.apply(this, args);
  const pipe = child.stdin?._handle;
  if (process.platform === "win32" && pipe) {
    child.stdin._write = (data, encoding, done) => {
      const chunk = Buffer.isBuffer(data) ? data : Buffer.from(data, encoding);
      const req = new WriteWrap();
      req.handle = pipe;
      req.oncomplete = () => {};
      req.buffer = chunk; // keep it alive until it's written
      const err = pipe.writeBuffer(req, chunk);
      done(err ? new Error(`pipe write failed: ${err}`) : undefined);
    };
  }
  return child;
};

// Its HTTP library also refuses to send a Cookie header, as a web browser would. A Roku has no
// such rule, so "cookie" comes off that list, in memory only.
const Module = require("node:module");
const compile = Module.prototype._compile;
Module.prototype._compile = function (code, file, ...rest) {
  if (/brs\.node\.js$/.test(file)) {
    const list = '"content-transfer-encoding","cookie","cookie2",';
    if (!code.includes(list)) throw new Error("sim-worker.cjs: brs-node changed; check its header list");
    code = code.replace(list, '"content-transfer-encoding",');
  }
  return compile.call(this, code, file, ...rest);
};
require("brs-node");
