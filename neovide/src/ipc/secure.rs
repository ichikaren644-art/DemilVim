//! Authenticated supervisor IPC client and framing helpers.
//!
//! The primary transport is an abstract AF_UNIX socket owned by the Termux
//! supervisor. Android SELinux can block cross-app abstract sockets, so the
//! client falls back to a loopback-only TCP listener published in the same
//! token file. Both transports use the same one-time token and framed JSON.

use std::io::{Read, Write};
use std::net::TcpStream;
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::time::Duration;

use anyhow::{Context, Result, bail};
use serde::Deserialize;
use serde::Serialize;
use serde::de::DeserializeOwned;
use serde_json::{Value, json};

#[cfg(target_os = "android")]
use std::os::android::net::SocketAddrExt;
#[cfg(target_os = "android")]
use std::os::unix::net::SocketAddr;

pub const PROTOCOL_VERSION: u8 = 1;
pub const MAX_FRAME_BYTES: usize = 1024 * 1024;
#[cfg(target_os = "android")]
pub const DEFAULT_TOKEN_PATH: &str = "/sdcard/Download/demilvim-ipc.json";

const IO_TIMEOUT: Duration = Duration::from_secs(5);
const LOOPBACK_HOST: &str = "127.0.0.1";

#[derive(Debug, Deserialize)]
struct TokenFile {
    v: u8,
    socket: String,
    token: String,
    #[serde(default)]
    tcp_port: Option<u16>,
}

#[derive(Debug, Serialize)]
struct Request {
    v: u8,
    id: u64,
    method: String,
    params: Value,
}

#[derive(Debug, Deserialize)]
struct Response {
    v: u8,
    id: Option<u64>,
    ok: bool,
    result: Option<Value>,
    error: Option<ResponseError>,
}

#[derive(Debug, Deserialize)]
struct ResponseError {
    code: String,
    message: String,
}

enum IpcStream {
    Unix(UnixStream),
    Tcp(TcpStream),
}

impl IpcStream {
    fn set_timeouts(&self) -> Result<()> {
        match self {
            Self::Unix(stream) => {
                stream.set_read_timeout(Some(IO_TIMEOUT))?;
                stream.set_write_timeout(Some(IO_TIMEOUT))?;
            }
            Self::Tcp(stream) => {
                stream.set_read_timeout(Some(IO_TIMEOUT))?;
                stream.set_write_timeout(Some(IO_TIMEOUT))?;
            }
        }
        Ok(())
    }
}

impl Read for IpcStream {
    fn read(&mut self, buffer: &mut [u8]) -> std::io::Result<usize> {
        match self {
            Self::Unix(stream) => stream.read(buffer),
            Self::Tcp(stream) => stream.read(buffer),
        }
    }
}

impl Write for IpcStream {
    fn write(&mut self, buffer: &[u8]) -> std::io::Result<usize> {
        match self {
            Self::Unix(stream) => stream.write(buffer),
            Self::Tcp(stream) => stream.write(buffer),
        }
    }

    fn flush(&mut self) -> std::io::Result<()> {
        match self {
            Self::Unix(stream) => stream.flush(),
            Self::Tcp(stream) => stream.flush(),
        }
    }
}

pub fn encode_frame<T: Serialize>(value: &T) -> Result<Vec<u8>> {
    let payload = serde_json::to_vec(value).context("failed to serialize IPC frame")?;
    if payload.is_empty() || payload.len() > MAX_FRAME_BYTES {
        bail!("IPC frame size {} is outside 1..={}", payload.len(), MAX_FRAME_BYTES);
    }
    let mut frame = Vec::with_capacity(4 + payload.len());
    frame.extend_from_slice(&(payload.len() as u32).to_le_bytes());
    frame.extend_from_slice(&payload);
    Ok(frame)
}

pub fn decode_frame<T: DeserializeOwned>(bytes: &[u8]) -> Result<T> {
    if bytes.len() < 4 {
        bail!("IPC frame is shorter than its length prefix");
    }
    let length = u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]) as usize;
    if length == 0 || length > MAX_FRAME_BYTES {
        bail!("IPC frame length {length} is outside 1..={MAX_FRAME_BYTES}");
    }
    if bytes.len() != 4 + length {
        bail!("IPC frame payload length does not match its prefix");
    }
    serde_json::from_slice(&bytes[4..]).context("failed to deserialize IPC frame")
}

fn write_frame<W: Write>(stream: &mut W, frame: &[u8]) -> Result<()> {
    stream.write_all(frame).context("failed to write IPC frame")?;
    stream.flush().context("failed to flush IPC frame")
}

fn read_frame<R: Read>(stream: &mut R) -> Result<Vec<u8>> {
    let mut header = [0u8; 4];
    stream.read_exact(&mut header).context("failed to read IPC frame prefix")?;
    let length = u32::from_le_bytes(header) as usize;
    if length == 0 || length > MAX_FRAME_BYTES {
        bail!("IPC response length {length} is outside 1..={MAX_FRAME_BYTES}");
    }
    let mut frame = vec![0u8; 4 + length];
    frame[..4].copy_from_slice(&header);
    stream.read_exact(&mut frame[4..]).context("failed to read IPC frame payload")?;
    Ok(frame)
}

pub struct SecureClient {
    stream: IpcStream,
    next_id: u64,
}

impl SecureClient {
    #[cfg(target_os = "android")]
    pub fn connect(token_path: &Path) -> Result<Self> {
        let raw = std::fs::read_to_string(token_path)
            .with_context(|| format!("failed to read IPC token file {}", token_path.display()))?;
        let token_file: TokenFile =
            serde_json::from_str(&raw).context("failed to parse IPC token file")?;
        if token_file.v != PROTOCOL_VERSION {
            bail!("unsupported IPC token protocol version {}", token_file.v);
        }

        let stream = match Self::connect_unix(&token_file.socket) {
            Ok(stream) => stream,
            Err(unix_error) => {
                let port = token_file.tcp_port.context(concat!(
                    "abstract IPC unavailable and no loopback TCP fallback: "
                ))?;
                if port == 0 {
                    bail!("invalid loopback IPC port 0");
                }
                let address = (LOOPBACK_HOST, port);
                let tcp = TcpStream::connect(address).with_context(|| {
                    format!(
                        "failed to connect to loopback IPC fallback {LOOPBACK_HOST}:{port} after abstract socket error: {unix_error:#}"
                    )
                })?;
                IpcStream::Tcp(tcp)
            }
        };
        stream.set_timeouts()?;

        let mut client = Self { stream, next_id: 1 };
        let authenticated = client.call("HELLO", json!({ "token": token_file.token }))?;
        if authenticated.get("authenticated") != Some(&Value::Bool(true)) {
            bail!("supervisor IPC HELLO did not authenticate");
        }
        Ok(client)
    }

    #[cfg(target_os = "android")]
    fn connect_unix(name: &str) -> Result<IpcStream> {
        let address = SocketAddr::from_abstract_name(name.as_bytes())
            .context("invalid IPC abstract socket name")?;
        let stream = UnixStream::connect_addr(&address)
            .context("failed to connect to abstract supervisor IPC endpoint")?;
        Ok(IpcStream::Unix(stream))
    }

    pub fn call(&mut self, method: &str, params: Value) -> Result<Value> {
        let id = self.next_id;
        self.next_id = self.next_id.wrapping_add(1);
        let request = Request {
            v: PROTOCOL_VERSION,
            id,
            method: method.to_owned(),
            params,
        };
        let frame = encode_frame(&request)?;
        write_frame(&mut self.stream, &frame)?;

        let raw = read_frame(&mut self.stream)?;
        let response: Response = decode_frame(&raw)?;
        if response.v != PROTOCOL_VERSION {
            bail!("unsupported IPC response version {}", response.v);
        }
        if response.id != Some(id) {
            bail!("IPC response id does not match request");
        }
        if response.ok {
            return Ok(response.result.unwrap_or(Value::Null));
        }
        match response.error {
            Some(error) => bail!("IPC {}: {}", error.code, error.message),
            None => bail!("IPC response reported failure without an error"),
        }
    }
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::{MAX_FRAME_BYTES, decode_frame, encode_frame};

    #[test]
    fn frame_roundtrip_preserves_json() {
        let value = json!({"v":1,"id":7,"method":"health","params":{}});
        let frame = encode_frame(&value).unwrap();
        let decoded: serde_json::Value = decode_frame(&frame).unwrap();
        assert_eq!(decoded, value);
    }

    #[test]
    fn frame_prefix_is_little_endian() {
        let frame = encode_frame(&json!({"ok":true})).unwrap();
        let length = u32::from_le_bytes([frame[0], frame[1], frame[2], frame[3]]) as usize;
        assert_eq!(length, frame.len() - 4);
        assert_eq!(frame[4], b'{');
    }

    #[test]
    fn oversized_frame_is_rejected() {
        let value = json!({"blob":"x".repeat(MAX_FRAME_BYTES)});
        assert!(encode_frame(&value).is_err());
    }

    #[test]
    fn truncated_frame_is_rejected() {
        let frame = encode_frame(&json!({"v":1})).unwrap();
        let mut truncated = frame.clone();
        truncated.pop();
        let result: Result<serde_json::Value, _> = decode_frame(&truncated);
        assert!(result.is_err());
    }
}
