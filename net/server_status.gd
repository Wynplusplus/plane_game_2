class_name ServerStatus
extends RefCounted
## Answers server-browser queries over UDP on the status port (game port + 1): a client,
## a LAN broadcast or the master server sends "CTRL?" + a 4-byte nonce and gets back
## "CTRL!" + the nonce + JSON (name, map, players, ...). Used for the server list, ping and
## LAN discovery. Replies are rate limited per address.

const QUERY := "CTRL?"
const REPLY := "CTRL!"
const MAX_PER_SECOND := 10

var _udp := PacketPeerUDP.new()
var _info: Callable
var _counts: Dictionary = {}       # address -> [second, count]

static func status_port(game_port: int) -> int:
	return game_port + 1

## Starts listening. `info` returns the Dictionary to send.
func start(port: int, info: Callable) -> Error:
	_info = info
	return _udp.bind(port)

func stop() -> void:
	_udp.close()

func poll() -> void:
	if not _udp.is_bound():
		return
	while _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		var ip := _udp.get_packet_ip()
		var port := _udp.get_packet_port()
		if pkt.size() != 9 or pkt.slice(0, 5).get_string_from_ascii() != QUERY:
			continue
		var sec := int(Time.get_ticks_msec() / 1000)
		var c: Array = _counts.get(ip, [sec, 0])
		if c[0] != sec:
			c = [sec, 0]
		c[1] += 1
		_counts[ip] = c
		if c[1] > MAX_PER_SECOND:
			continue
		if _counts.size() > 4096:
			_counts.clear()
		var reply := REPLY.to_ascii_buffer() + pkt.slice(5, 9) + JSON.stringify(_info.call()).to_utf8_buffer()
		_udp.set_dest_address(ip, port)
		_udp.put_packet(reply)

## A query packet with this nonce.
static func make_query(nonce: int) -> PackedByteArray:
	var b := QUERY.to_ascii_buffer()
	b.resize(9)
	b.encode_u32(5, nonce)
	return b

## Parses a reply: {nonce, info} or {} if it isn't one.
static func parse_reply(pkt: PackedByteArray) -> Dictionary:
	if pkt.size() < 10 or pkt.size() > 4096 or pkt.slice(0, 5).get_string_from_ascii() != REPLY:
		return {}
	var info: Variant = JSON.parse_string(pkt.slice(9).get_string_from_utf8())
	if not info is Dictionary:
		return {}
	return {"nonce": pkt.decode_u32(5), "info": info}
