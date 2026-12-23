// The backend under test sends its mail through this relay to Mailpit, so that a spec can have one delivery fail without
// stopping the mail catcher the other specs share. Everything passes through unchanged, with one exception: the second
// message to an address that starts with "refuse-second" is refused (the first and the third are delivered).
import { connect, createServer } from "node:net";
import process from "node:process";

const port = Number(process.env.E2E_SMTP_RELAY_PORT);
const mailpitPort = Number(process.env.MAILPIT_SMTP_PORT ?? 1025);
const messages = new Map();

createServer((backend) => {
  const mailpit = connect(mailpitPort, "localhost");
  mailpit.pipe(backend);
  let pending = "";
  // latin1 keeps every byte as it is, both ways.
  backend.setEncoding("latin1");
  backend.on("data", (chunk) => {
    const lines = (pending + chunk).split("\n");
    pending = lines.pop();
    for (const line of lines) {
      const address = /^RCPT TO:<(refuse-second[^>]*)>/i.exec(line)?.[1].toLowerCase();
      if (address) {
        messages.set(address, (messages.get(address) ?? 0) + 1);
        if (messages.get(address) === 2) {
          backend.write("550 5.1.1 refused for the test\r\n");
          continue;
        }
      }
      mailpit.write(`${line}\n`, "latin1");
    }
  });
  backend.on("end", () => mailpit.end());
  backend.on("error", () => mailpit.destroy());
  mailpit.on("error", () => backend.destroy());
}).listen(port, "127.0.0.1");
