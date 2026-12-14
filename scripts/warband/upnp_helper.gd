class_name UPnPHelper
extends RefCounted
## Non-blocking background UPnP UDP port forwarding and local/Tailscale IP discovery
## for Blood Champions hosts. Completely inert in headless tests so no multicast
## sockets or background threads run during automated regressions.

signal completed(ok: bool, external_ip: String, message: String)

var mapped_port := 0
var external_ip := ""
var status := ""
var active := false

var _thread: Thread = null
var _upnp: UPNP = null
var _closing := false


func open_port(port: int) -> void:
	if port < 1024 or port > 65535:
		return
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_args().has("--script"):
		return
	close_port()
	_closing = false
	mapped_port = port
	external_ip = ""
	status = "Checking UPnP…"
	_thread = Thread.new()
	if _thread.start(_worker_open.bind(port)) != OK:
		_thread = null
		status = ""
		mapped_port = 0


func close_port() -> void:
	_closing = true
	if _thread != null:
		if _thread.is_started():
			_thread.wait_to_finish()
		_thread = null
	if active and _upnp != null and mapped_port > 0:
		_upnp.delete_port_mapping(mapped_port, "UDP")
	_upnp = null
	active = false
	mapped_port = 0
	external_ip = ""
	status = ""


func _worker_open(port: int) -> void:
	var upnp := UPNP.new()
	var err := upnp.discover(2000, 2, "InternetGatewayDevice")
	if err != UPNP.UPNP_RESULT_SUCCESS or upnp.get_device_count() <= 0:
		_finish_open.call_deferred(null, false, "", "UPnP router not found")
		return
	var gw := upnp.get_gateway()
	if gw == null or not gw.is_valid_gateway():
		_finish_open.call_deferred(null, false, "", "UPnP gateway invalid")
		return
	var map_err := upnp.add_port_mapping(port, port, "Blood Champions", "UDP", 0)
	if map_err != UPNP.UPNP_RESULT_SUCCESS:
		_finish_open.call_deferred(null, false, "", "UPnP mapping refused (%d)" % map_err)
		return
	var ext := str(upnp.query_external_address()).strip_edges()
	_finish_open.call_deferred(upnp, true, ext, "UPnP open")


func _finish_open(upnp: UPNP, ok: bool, ext_ip: String, message: String) -> void:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
	_thread = null
	if _closing:
		if ok and upnp != null and mapped_port > 0:
			upnp.delete_port_mapping(mapped_port, "UDP")
		return
	_upnp = upnp if ok else null
	active = ok
	external_ip = ext_ip if ok else ""
	status = message
	completed.emit(ok, external_ip, message)


## Discover the host's best local / Tailscale IPv4 addresses without network I/O.
static func local_addresses() -> Dictionary:
	var tailscale := ""
	var lan := ""
	for raw in IP.get_local_addresses():
		var addr := str(raw).strip_edges()
		if addr.is_empty() or addr.begins_with("127.") or addr == "::1" or addr.begins_with("fe80:") or addr.begins_with("169.254."):
			continue
		if _is_tailscale_ipv4(addr):
			if tailscale.is_empty():
				tailscale = addr
		elif _is_lan_ipv4(addr):
			if lan.is_empty():
				lan = addr
	return {
		"tailscale": tailscale,
		"lan": lan,
		"best": tailscale if not tailscale.is_empty() else (lan if not lan.is_empty() else "127.0.0.1"),
	}


static func _is_tailscale_ipv4(addr: String) -> bool:
	var parts := addr.split(".")
	if parts.size() != 4:
		return false
	if not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return false
	var a := int(parts[0])
	var b := int(parts[1])
	return a == 100 and b >= 64 and b <= 127


static func _is_lan_ipv4(addr: String) -> bool:
	var parts := addr.split(".")
	if parts.size() != 4:
		return false
	if not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return false
	var a := int(parts[0])
	var b := int(parts[1])
	return a == 10 or (a == 192 and b == 168) or (a == 172 and b >= 16 and b <= 31)


## Parse `host`, `host:port`, or `[ipv6]:port` into `{address, port}` (`port = -1` if absent).
static func parse_endpoint(raw: String) -> Dictionary:
	var text := raw.strip_edges()
	if text.is_empty():
		return {"address": "", "port": -1}
	if text.begins_with("["):
		var close := text.find("]")
		if close > 1:
			var host := text.substr(1, close - 1).strip_edges()
			var rest := text.substr(close + 1).strip_edges()
			if rest.begins_with(":"):
				var port_str := rest.substr(1).strip_edges()
				if port_str.is_valid_int():
					return {"address": host, "port": int(port_str)}
			return {"address": host, "port": -1}
	var first_colon := text.find(":")
	var last_colon := text.rfind(":")
	if first_colon > 0 and first_colon == last_colon:
		var host := text.substr(0, last_colon).strip_edges()
		var port_str := text.substr(last_colon + 1).strip_edges()
		if port_str.is_valid_int():
			return {"address": host, "port": int(port_str)}
	return {"address": text, "port": -1}
