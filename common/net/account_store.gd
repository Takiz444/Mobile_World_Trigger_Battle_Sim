class_name AccountStore
extends RefCounted
## Remembers the local player's account per server URL in user://account.json,
## so the Hangar can queue without re-registering. A guest account has no
## email (it lives on this device, and the server ties it to the network); a signed-in one has its email.

const PATH := "user://account.json"
## Browser localStorage key for web builds (synchronous; IDBFS needs no flush).
const WEB_KEY := "trion_tactics_accounts"


## Whether `account` (as saved here) is signed in with an email.
static func is_signed_in(account: Dictionary) -> bool:
	return str(account.get("email", "")) != ""


## Returns {player_id, secret, name, email} for `server_url`, or {} if none saved.
static func load_for(server_url: String) -> Dictionary:
	var all := _read()
	var entry: Variant = all.get(server_url.rstrip("/"))
	return entry if entry is Dictionary else {}


static func save_for(server_url: String, account: Dictionary) -> void:
	var all := _read()
	all[server_url.rstrip("/")] = {
		"player_id": str(account.get("player_id", "")),
		"secret": str(account.get("secret", "")),
		"name": str(account.get("name", "")),
		"email": str(account.get("email", "")),
	}
	_write(all)


static func clear_for(server_url: String) -> void:
	var all := _read()
	all.erase(server_url.rstrip("/"))
	_write(all)


static func _write(all: Dictionary) -> void:
	var text := JSON.stringify(all)
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
	_web_save(text)


static func _read() -> Dictionary:
	var web_text := _web_load()
	if web_text != "":
		var web_parsed: Variant = JSON.parse_string(web_text)
		if web_parsed is Dictionary:
			return web_parsed
	if not FileAccess.file_exists(PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}


## No-op off web; desktop/iOS/headless behavior is unchanged.
static func _web_save(text: String) -> void:
	if not OS.has_feature("web"):
		return
	var key := JSON.stringify(WEB_KEY)
	var payload := JSON.stringify(text)
	JavaScriptBridge.eval(
		"(function(){ try { window.localStorage.setItem(%s, %s); } catch (e) {} })()" % [key, payload],
		true
	)


## Returns "" off web or when nothing is stored (caller falls back to disk).
static func _web_load() -> String:
	if not OS.has_feature("web"):
		return ""
	var key := JSON.stringify(WEB_KEY)
	var res: Variant = JavaScriptBridge.eval(
		"(function(){ try { return window.localStorage.getItem(%s) || ''; } catch (e) { return ''; } })()" % key,
		true
	)
	return res if res is String else ""
