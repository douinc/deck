//! Bluetooth LE peripheral (GATT server): the Windows side of
//! `MacApp/Services/BluetoothPeripheralTransport.swift`.
//!
//! Publishes the Deck service with `GattServiceProvider` and advertises it
//! (discoverable + connectable). Remotes write wire strings to `command`;
//! a `keepalive` is answered with a `keepalive_ack` notification on `ack`
//! to the subscribed client that sent it; `name` is a static read value
//! holding this PC's display name.
//!
//! **Advertisement local name.** `GattServiceProvider` doesn't let an app
//! set the advertised local name: Windows advertises the service UUID, and
//! the PC's own Bluetooth name (if anything) in the scan response. Remotes
//! find receivers by service UUID and read the `name` characteristic, so
//! the `Deck` local name in Protocol.md is not needed to connect.
//!
//! **Adapter support.** Advertising a GATT service needs an adapter and
//! driver that support the LE peripheral role
//! (`BluetoothAdapter::IsPeripheralRoleSupported`); many older USB dongles
//! and some laptop radios don't. The tray menu says so.
//!
//! **Ordering.** Writes are applied in the order Windows raises
//! `WriteRequested`, which it does one at a time per characteristic in
//! practice; the handler only queues the decoded message, so it returns
//! quickly.

use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use windows::core::{Ref, GUID};
use windows::Devices::Bluetooth::GenericAttributeProfile::{
    GattCharacteristicProperties, GattLocalCharacteristic, GattLocalCharacteristicParameters, GattLocalService,
    GattProtectionLevel, GattProtocolError, GattServiceProvider, GattServiceProviderAdvertisementStatus,
    GattServiceProviderAdvertisementStatusChangedEventArgs, GattServiceProviderAdvertisingParameters, GattSession,
    GattWriteOption, GattWriteRequestedEventArgs,
};
use windows::Devices::Bluetooth::{BluetoothAdapter, BluetoothError};
use windows::Devices::Radios::{Radio, RadioState};
use windows::Foundation::TypedEventHandler;
use windows::Storage::Streams::{DataReader, DataWriter, IBuffer};

use super::input::Job;
use super::{lock, BleStatus, Shared};
use crate::protocol::{self, uuids, Message, PointerMessage, HELLO_PREFIX, KEEPALIVE_ACK, STALE_TIMEOUT_SECS};

/// How often the Bluetooth thread checks the adapter and prunes stale remotes.
const TICK: Duration = Duration::from_secs(3);
/// Shown until a remote says its name with `hello:`.
const DEFAULT_REMOTE_NAME: &str = "Phone";

pub struct Feedback(Sender<Control>);

impl Feedback {
    pub fn snapped(&self, device: &str) {
        let _ = self.0.send(Control::Snapped(device.to_owned()));
    }
}

enum Control {
    Snapped(String),
    Start,
    Stop,
    Quit,
}

/// Owner of the Bluetooth thread.
pub struct Ble {
    tx: Sender<Control>,
    thread: Option<JoinHandle<()>>,
}

impl Ble {
    /// Starts the Bluetooth thread, listening straight away.
    pub fn spawn(shared: Arc<Shared>, input: Sender<Job>) -> Ble {
        let (tx, rx) = channel();
        let link = Arc::new(Link {
            shared,
            input,
            accepting: AtomicBool::new(false),
            clients: Mutex::new(HashMap::new()),
            ack: Mutex::new(None),
        });
        let thread = thread::Builder::new()
            .name("deck-bluetooth".into())
            .spawn(move || control_loop(rx, link))
            .expect("spawn bluetooth thread");
        Ble { tx, thread: Some(thread) }
    }

    pub fn feedback(&self) -> Feedback {
        Feedback(self.tx.clone())
    }

    pub fn set_listening(&self, listening: bool) {
        let _ = self.tx.send(if listening { Control::Start } else { Control::Stop });
    }

    /// Withdraws the service and waits for the thread to finish.
    pub fn shutdown(mut self) {
        let _ = self.tx.send(Control::Quit);
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

// MARK: - Connected remotes

struct Client {
    name: String,
    last_seen: Instant,
}

/// State shared by the Bluetooth thread and the WinRT callbacks.
struct Link {
    shared: Arc<Shared>,
    input: Sender<Job>,
    /// False while stopped: writes are refused.
    accepting: AtomicBool,
    /// Keyed by the remote's Bluetooth device id.
    clients: Mutex<HashMap<String, Client>>,
    ack: Mutex<Option<GattLocalCharacteristic>>,
}

impl Link {
    /// Marks a remote as heard from; returns true if it is new.
    fn touch(&self, clients: &mut HashMap<String, Client>, device: &str) -> bool {
        match clients.get_mut(device) {
            Some(client) => {
                client.last_seen = Instant::now();
                false
            }
            None => {
                clients
                    .insert(device.to_string(), Client { name: DEFAULT_REMOTE_NAME.into(), last_seen: Instant::now() });
                true
            }
        }
    }

    fn publish(&self, clients: &HashMap<String, Client>) {
        let mut names: Vec<String> = clients.values().map(|c| c.name.clone()).collect();
        names.sort();
        let empty = names.is_empty();
        self.shared.set_devices(names);
        if empty {
            // A remote that drops mid-typing can't say it stopped.
            let _ = self.input.send(Job::AllDisconnected);
        }
    }

    fn drop_all(&self) {
        let mut clients = lock(&self.clients);
        if !clients.is_empty() {
            clients.clear();
            self.publish(&clients);
        }
    }

    /// Drops remotes unheard from for 15 s. A phone that stops talking (app
    /// suspended, out of range) doesn't always unsubscribe.
    fn prune(&self) {
        let cutoff = Duration::from_secs(STALE_TIMEOUT_SECS);
        let mut clients = lock(&self.clients);
        let before = clients.len();
        clients.retain(|_, c| c.last_seen.elapsed() < cutoff);
        if clients.len() != before {
            self.publish(&clients);
        }
    }

    /// One complete write to `command`.
    fn handle(&self, device: &str, bytes: &[u8]) {
        let Ok(text) = std::str::from_utf8(bytes) else { return };
        {
            let mut clients = lock(&self.clients);
            let mut changed = self.touch(&mut clients, device);
            if let Some(name) = text.strip_prefix(HELLO_PREFIX) {
                if let Some(client) = clients.get_mut(device) {
                    if !name.is_empty() && client.name != name {
                        client.name = name.to_string();
                        changed = true;
                    }
                }
            }
            if changed {
                self.publish(&clients);
            }
        }
        match protocol::parse(text) {
            Some(Message::Keepalive) => self.notify(device, KEEPALIVE_ACK),
            Some(Message::KeepaliveAck) | Some(Message::Hello(_)) | None => {}
            Some(message) => {
                if message == Message::Pointer(PointerMessage::Release) {
                    self.notify(device, protocol::POINTER_CAN_DRAG);
                }
                let _ = self.input.send(Job::Apply(message, device.to_owned()));
            }
        }
    }

    /// Send replies only to the subscriber that generated the input.
    fn notify(&self, device: &str, message: &str) {
        let Some(ack) = lock(&self.ack).clone() else { return };
        let Ok(clients) = ack.SubscribedClients() else { return };
        for client in clients {
            let matches = client.Session().ok().and_then(|s| device_id(&s)).is_some_and(|id| id == device);
            if matches {
                if let Ok(buffer) = buffer_from(message.as_bytes()) {
                    let _ = ack.NotifyValueForSubscribedClientAsync(&buffer, &client);
                }
                break;
            }
        }
    }

    /// The `ack` subscriber list changed: a remote subscribed (the link is
    /// ready) or unsubscribed (gone).
    fn subscribers_changed(&self, ack: &GattLocalCharacteristic) {
        let Ok(list) = ack.SubscribedClients() else { return };
        let subscribed: HashSet<String> =
            list.into_iter().filter_map(|c| c.Session().ok().and_then(|s| device_id(&s))).collect();
        let mut clients = lock(&self.clients);
        let mut changed = false;
        for id in &subscribed {
            changed |= self.touch(&mut clients, id);
        }
        let before = clients.len();
        clients.retain(|id, _| subscribed.contains(id));
        changed |= clients.len() != before;
        if changed {
            self.publish(&clients);
        }
    }
}

// MARK: - Thread

fn control_loop(rx: Receiver<Control>, link: Arc<Link>) {
    let mut wanted = true;
    let mut server: Option<Server> = None;
    let mut next_check = Instant::now() + TICK;
    loop {
        match rx.recv_timeout(next_check.saturating_duration_since(Instant::now())) {
            Ok(Control::Snapped(device)) => {
                if wanted && !device.is_empty() && lock(&link.clients).contains_key(&device) {
                    link.notify(&device, protocol::POINTER_SNAPPED);
                }
                if Instant::now() < next_check {
                    continue;
                }
            }
            Ok(Control::Start) => wanted = true,
            Ok(Control::Stop) => {
                wanted = false;
                if let Some(s) = server.take() {
                    s.stop(&link);
                }
                link.drop_all();
                link.shared.set_status(BleStatus::Paused);
            }
            Ok(Control::Quit) | Err(RecvTimeoutError::Disconnected) => break,
            Err(RecvTimeoutError::Timeout) => {}
        }
        if wanted {
            server = ensure_running(server, &link);
        }
        link.prune();
        next_check = Instant::now() + TICK;
    }
    if let Some(s) = server.take() {
        s.stop(&link);
    }
}

/// Keeps a healthy server, or tears down a broken one and tries again.
fn ensure_running(server: Option<Server>, link: &Arc<Link>) -> Option<Server> {
    if let Some(s) = server {
        match s.health() {
            Health::Running => {
                link.shared.set_status(BleStatus::Advertising);
                return Some(s);
            }
            Health::Pending => return Some(s),
            Health::RadioOff => {
                s.stop(link);
                link.drop_all();
                link.shared.set_status(BleStatus::RadioOff);
                return None;
            }
            Health::Broken => {
                s.stop(link);
                link.drop_all();
            }
        }
    }
    match Server::start(link) {
        Ok(s) => Some(s),
        Err(status) => {
            link.shared.set_status(status);
            None
        }
    }
}

// MARK: - GATT server

enum Health {
    Running,
    Pending,
    RadioOff,
    Broken,
}

struct Server {
    provider: GattServiceProvider,
    radio: Option<Radio>,
    command: GattLocalCharacteristic,
    ack: GattLocalCharacteristic,
    _name: GattLocalCharacteristic,
    write_token: i64,
    subscribe_token: i64,
    status_token: i64,
}

impl Server {
    fn start(link: &Arc<Link>) -> Result<Server, BleStatus> {
        let adapter = BluetoothAdapter::GetDefaultAsync().and_then(|op| op.join()).map_err(|_| BleStatus::NoAdapter)?;
        if !adapter.IsLowEnergySupported().unwrap_or(false) || !adapter.IsPeripheralRoleSupported().unwrap_or(false) {
            return Err(BleStatus::PeripheralUnsupported);
        }
        let radio = adapter.GetRadioAsync().and_then(|op| op.join()).ok();
        if let Some(radio) = &radio {
            if radio.State().ok() != Some(RadioState::On) {
                return Err(BleStatus::RadioOff);
            }
        }

        let result = GattServiceProvider::CreateAsync(guid(uuids::SERVICE)).and_then(|op| op.join()).map_err(error)?;
        let bt_error = result.Error().map_err(error)?;
        if bt_error != BluetoothError::Success {
            return Err(match bt_error {
                BluetoothError::RadioNotAvailable => BleStatus::RadioOff,
                BluetoothError::NotSupported => BleStatus::PeripheralUnsupported,
                other => BleStatus::Error(format!("could not create the service ({})", other.0)),
            });
        }
        let provider = result.ServiceProvider().map_err(error)?;
        let service = provider.Service().map_err(error)?;

        let command = characteristic(
            &service,
            uuids::COMMAND,
            GattCharacteristicProperties::Write | GattCharacteristicProperties::WriteWithoutResponse,
            None,
        )?;
        let ack = characteristic(&service, uuids::ACK, GattCharacteristicProperties::Notify, None)?;
        let name = characteristic(
            &service,
            uuids::NAME,
            GattCharacteristicProperties::Read,
            Some(link.shared.display_name.as_bytes()),
        )?;

        // Handlers hold the link, not the server, so dropping the server
        // (after removing the handlers) releases the GATT objects.
        let on_write = {
            let link = link.clone();
            TypedEventHandler::new(move |_: Ref<GattLocalCharacteristic>, args: Ref<GattWriteRequestedEventArgs>| {
                if let Some(args) = args.as_ref() {
                    on_write(&link, args);
                }
                Ok(())
            })
        };
        let on_subscribers = {
            let link = link.clone();
            TypedEventHandler::new(move |sender: Ref<GattLocalCharacteristic>, _: Ref<windows::core::IInspectable>| {
                if let Some(ack) = sender.as_ref() {
                    link.subscribers_changed(ack);
                }
                Ok(())
            })
        };
        let on_status = {
            let link = link.clone();
            TypedEventHandler::new(
                move |_: Ref<GattServiceProvider>,
                      args: Ref<GattServiceProviderAdvertisementStatusChangedEventArgs>| {
                    if let Some(args) = args.as_ref() {
                        if let Ok(status) = args.Status() {
                            if is_advertising(status) {
                                link.shared.set_status(BleStatus::Advertising);
                            } else if status == GattServiceProviderAdvertisementStatus::Aborted {
                                let detail = args.Error().map(|e| e.0).unwrap_or(-1);
                                link.shared.set_status(BleStatus::Error(format!("advertising stopped ({detail})")));
                            }
                        }
                    }
                    Ok(())
                },
            )
        };
        let write_token = command.WriteRequested(&on_write).map_err(error)?;
        let subscribe_token = ack.SubscribedClientsChanged(&on_subscribers).map_err(error)?;
        let status_token = provider.AdvertisementStatusChanged(&on_status).map_err(error)?;

        *lock(&link.ack) = Some(ack.clone());
        link.accepting.store(true, Ordering::SeqCst);

        let server = Server { provider, radio, command, ack, _name: name, write_token, subscribe_token, status_token };
        if let Err(e) = server.advertise() {
            server.stop(link);
            return Err(error(e));
        }
        Ok(server)
    }

    fn advertise(&self) -> windows::core::Result<()> {
        let params = GattServiceProviderAdvertisingParameters::new()?;
        params.SetIsDiscoverable(true)?;
        params.SetIsConnectable(true)?;
        self.provider.StartAdvertisingWithParameters(&params)
    }

    fn health(&self) -> Health {
        if let Some(radio) = &self.radio {
            if radio.State().ok() != Some(RadioState::On) {
                return Health::RadioOff;
            }
        }
        match self.provider.AdvertisementStatus() {
            Ok(status) if is_advertising(status) => Health::Running,
            Ok(GattServiceProviderAdvertisementStatus::Created) => Health::Pending,
            Ok(GattServiceProviderAdvertisementStatus::Stopped) => {
                // Stopped without us asking (e.g. the stack restarted): resume.
                if self.advertise().is_ok() {
                    Health::Pending
                } else {
                    Health::Broken
                }
            }
            _ => Health::Broken,
        }
    }

    /// Stops advertising and withdraws the service, so a remote that is still
    /// connected at the Bluetooth level can no longer send commands.
    fn stop(self, link: &Link) {
        link.accepting.store(false, Ordering::SeqCst);
        *lock(&link.ack) = None;
        let _ = self.provider.StopAdvertising();
        let _ = self.command.RemoveWriteRequested(self.write_token);
        let _ = self.ack.RemoveSubscribedClientsChanged(self.subscribe_token);
        let _ = self.provider.RemoveAdvertisementStatusChanged(self.status_token);
        // Dropping the last reference to the provider removes the service.
    }
}

fn is_advertising(status: GattServiceProviderAdvertisementStatus) -> bool {
    status == GattServiceProviderAdvertisementStatus::Started
        || status == GattServiceProviderAdvertisementStatus::StartedWithoutAllAdvertisementData
}

fn characteristic(
    service: &GattLocalService,
    uuid: u128,
    properties: GattCharacteristicProperties,
    static_value: Option<&[u8]>,
) -> Result<GattLocalCharacteristic, BleStatus> {
    (|| {
        let params = GattLocalCharacteristicParameters::new()?;
        params.SetCharacteristicProperties(properties)?;
        // No pairing, bonding or encryption on any characteristic.
        params.SetReadProtectionLevel(GattProtectionLevel::Plain)?;
        params.SetWriteProtectionLevel(GattProtectionLevel::Plain)?;
        if let Some(value) = static_value {
            params.SetStaticValue(&buffer_from(value)?)?;
        }
        let result = service.CreateCharacteristicAsync(guid(uuid), &params)?.join()?;
        let bt_error = result.Error()?;
        if bt_error != BluetoothError::Success {
            return Err(windows::core::Error::new(
                windows::core::HRESULT(0x8000_4005u32 as i32),
                format!("could not create characteristic ({})", bt_error.0),
            ));
        }
        result.Characteristic()
    })()
    .map_err(error)
}

/// `WriteRequested` on `command`.
fn on_write(link: &Link, args: &GattWriteRequestedEventArgs) {
    let Ok(deferral) = args.GetDeferral() else { return };
    let _ = (|| -> windows::core::Result<()> {
        let device = args.Session().ok().and_then(|s| device_id(&s)).unwrap_or_default();
        let request = args.GetRequestAsync()?.join()?;
        let with_response = request.Option()? == GattWriteOption::WriteWithResponse;
        if !link.accepting.load(Ordering::SeqCst) {
            if with_response {
                request.RespondWithProtocolError(GattProtocolError::WriteNotPermitted()?)?;
            }
            return Ok(());
        }
        // Every message fits one packet; a long (offset) write isn't one of ours.
        if request.Offset()? == 0 {
            let bytes = read_buffer(&request.Value()?)?;
            link.handle(&device, &bytes);
        }
        if with_response {
            request.Respond()?;
        }
        Ok(())
    })();
    let _ = deferral.Complete();
}

fn device_id(session: &GattSession) -> Option<String> {
    session.DeviceId().and_then(|d| d.Id()).ok().map(|id| id.to_string_lossy())
}

fn buffer_from(bytes: &[u8]) -> windows::core::Result<IBuffer> {
    let writer = DataWriter::new()?;
    writer.WriteBytes(bytes)?;
    writer.DetachBuffer()
}

fn read_buffer(buffer: &IBuffer) -> windows::core::Result<Vec<u8>> {
    let len = buffer.Length()? as usize;
    let mut bytes = vec![0u8; len];
    if len > 0 {
        DataReader::FromBuffer(buffer)?.ReadBytes(&mut bytes)?;
    }
    Ok(bytes)
}

fn guid(value: u128) -> GUID {
    GUID::from_u128(value)
}

fn error(e: windows::core::Error) -> BleStatus {
    let message = e.message();
    let message = message.trim();
    BleStatus::Error(if message.is_empty() { format!("{:?}", e.code()) } else { message.to_string() })
}
