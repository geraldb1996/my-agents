class_name ChatPanel
extends PanelContainer

const SENDER_COLORS := [
	Color(0.4, 0.8, 1),
	Color(0.5, 1, 0.6),
	Color(1, 0.8, 0.4),
	Color(1, 0.55, 0.85),
	Color(0.85, 0.6, 1),
	Color(1, 0.65, 0.4),
	Color(0.5, 1, 0.9),
	Color(0.9, 0.9, 0.4),
]

const TYPING_STATES := ["thinking", "working", "reading", "coding", "terminal", "searching", "question", "approval"]
const MAX_BUBBLE_CHARS := 4000

@onready var messages_box: VBoxContainer = %MessagesBox
@onready var scroll: ScrollContainer = %Scroll
@onready var typing_label: Label = %TypingLabel
@onready var input_edit: LineEdit = %InputEdit
@onready var _msg_sound: AudioStreamPlayer = %MsgSound

var _typing: Dictionary = {}
var _filter_name := ""
var _opt_ids: Array[String] = []
var _copy_menu: PopupMenu
var _copy_content := ""
var _reply_agent_id := ""
var _mention_menu: PopupMenu
var _mention_tokens: Array[String] = []
var _message_dialog: AcceptDialog
var _message_body: RichTextLabel
var _message_avatar: CharacterAvatar
var _dialog_agent_id := ""
var _visible_messages: Array[Dictionary] = []
var _dialog_message_index := -1
var _previous_message_button: Button
var _next_message_button: Button
var _autoscroll_pending := false


func _ready() -> void:
	_msg_sound.bus = SystemSettings.UI_AUDIO_BUS
	SystemSettings.settings_changed.connect(_on_settings_changed)
	ThemeManager.theme_changed.connect(_on_theme_changed)
	%SendButton.pressed.connect(_on_send_pressed)
	%AttachButton.pressed.connect(_on_attach_pressed)
	%AttachmentDialog.file_selected.connect(_on_attachment_selected)
	%ClearButton.pressed.connect(_on_clear_pressed)
	%ClearDialog.confirmed.connect(_on_clear_confirmed)
	%AgentFilter.item_selected.connect(_on_filter_selected)
	input_edit.text_submitted.connect(func(_t): _on_send_pressed())
	input_edit.text_changed.connect(_on_input_changed)
	EventBus.chat_message.connect(_on_chat_message)
	EventBus.agent_state_changed.connect(_on_state_changed)
	EventBus.profile_deleted.connect(_on_profile_deleted)
	EventBus.profile_saved.connect(_on_profile_saved)
	_build_filter_options()
	_populate_history()


func _build_filter_options() -> void:
	var keep_name := _filter_name
	var keep_id := ""
	if %AgentFilter.selected >= 0 and %AgentFilter.selected < _opt_ids.size():
		keep_id = _opt_ids[%AgentFilter.selected]
	%AgentFilter.clear()
	_opt_ids.clear()
	_opt_ids.append("")
	%AgentFilter.add_item("All agents")
	for agent_id in ProfileStore.profiles:
		var profile := ProfileStore.get_profile(agent_id)
		if profile == null:
			continue
		_opt_ids.append(agent_id)
		%AgentFilter.add_item(profile.name)
	var idx := 0
	for i in range(1, _opt_ids.size()):
		if not keep_id.is_empty() and _opt_ids[i] == keep_id:
			idx = i
			break
		var profile := ProfileStore.get_profile(_opt_ids[i])
		if profile != null and profile.name == keep_name:
			idx = i
			break
	%AgentFilter.select(idx)
	_filter_name = "" if idx == 0 else %AgentFilter.get_item_text(idx)


func _on_filter_selected(index: int) -> void:
	_filter_name = "" if index <= 0 else %AgentFilter.get_item_text(index)
	_populate_history()


func _passes_filter(sender: String, is_agent: bool) -> bool:
	if _filter_name.is_empty():
		return true
	if is_agent:
		return sender == _filter_name
	return sender == "user"


func _on_clear_pressed() -> void:
	%ClearDialog.popup_centered()


func _on_clear_confirmed() -> void:
	ProfileStore.clear_chat_history()
	_visible_messages.clear()
	_dialog_message_index = -1
	if _message_dialog != null:
		_message_dialog.hide()
	for child in messages_box.get_children():
		child.queue_free()


func _populate_history() -> void:
	_visible_messages.clear()
	for child in messages_box.get_children():
		child.queue_free()
	for msg in ProfileStore.chat_history:
		if msg is Dictionary:
			var sender := str(msg.get("sender", "?"))
			var content := str(msg.get("content", ""))
			var timestamp := int(msg.get("timestamp", 0))
			var is_agent := bool(msg.get("is_agent", false))
			if _passes_filter(sender, is_agent):
				_visible_messages.append(msg)
				_add_bubble(sender, content, timestamp, is_agent, _visible_messages.size() - 1)
	_autoscroll()


func _on_chat_message(sender: String, content: String, _mentions: Array, timestamp: int, is_agent: bool) -> void:
	_play_msg_sound()
	if not _passes_filter(sender, is_agent):
		return
	_visible_messages.append({
		"sender": sender,
		"content": content,
		"timestamp": timestamp,
		"is_agent": is_agent,
	})
	_add_bubble(sender, content, timestamp, is_agent, _visible_messages.size() - 1)
	if _message_dialog != null and _message_dialog.visible:
		_update_message_navigation()
	_autoscroll()


func _bubble_text(content: String) -> String:
	if content.length() <= MAX_BUBBLE_CHARS:
		return content
	return content.substr(0, MAX_BUBBLE_CHARS) + "\n…"


func _add_bubble(sender: String, content: String, timestamp: int, is_agent: bool, message_index: int) -> void:
	var is_user := sender == "user"
	var is_system := sender == "system"
	var agent_id := _find_agent_id_by_name(sender) if is_agent else ""
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	if is_user:
		var spacer_left := Control.new()
		spacer_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(spacer_left)

	var bubble := PanelContainer.new()
	bubble.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var sb := StyleBoxFlat.new()
	if is_user:
		sb.bg_color = ThemeManager.color("bubble_user")
	elif is_system:
		sb.bg_color = ThemeManager.color("bubble_system")
	else:
		sb.bg_color = ThemeManager.color("bubble_agent")
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	bubble.add_theme_stylebox_override("panel", sb)
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_FILL

	var header := HBoxContainer.new()
	var sender_label := Label.new()
	if is_agent:
		sender_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var color: Color = ThemeManager.color("text")
	if is_agent:
		color = SENDER_COLORS[hash(sender) % SENDER_COLORS.size()]
	elif is_system:
		color = ThemeManager.color("warning")
	sender_label.text = sender if is_agent else ("You" if is_user else "System")
	sender_label.modulate = color
	sender_label.add_theme_font_size_override("font_size", 13)
	sender_label.add_theme_color_override("font_color", color)
	header.add_child(sender_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var time_label := Label.new()
	time_label.text = _format_time(timestamp)
	time_label.modulate = ThemeManager.color("muted")
	time_label.add_theme_font_size_override("font_size", 11)
	header.add_child(time_label)
	inner.add_child(header)

	var body := Label.new()
	body.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	body.text = _bubble_text(content)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_FILL
	body.custom_minimum_size = Vector2(280, 0)
	inner.add_child(body)

	bubble.add_child(inner)
	row.add_child(bubble)
	bubble.tooltip_text = "Double-click to enlarge message"
	bubble.gui_input.connect(_on_bubble_gui_input.bind(message_index))

	if not is_user:
		var spacer_right := Control.new()
		spacer_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(spacer_right)

	messages_box.add_child(row)


func _on_bubble_gui_input(event: InputEvent, message_index: int) -> void:
	if not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
		accept_event()
		_show_message_dialog(message_index)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		if message_index < 0 or message_index >= _visible_messages.size():
			return
		var message := _visible_messages[message_index]
		var sender := str(message.get("sender", "?"))
		var agent_id := _find_agent_id_by_name(sender) if bool(message.get("is_agent", false)) else ""
		_copy_content = str(message.get("content", ""))
		_show_copy_menu(sender, agent_id)


func _show_message_dialog(message_index: int) -> void:
	if message_index < 0 or message_index >= _visible_messages.size():
		return
	if _message_dialog == null:
		_message_dialog = AcceptDialog.new()
		_message_dialog.name = "MessageDialog"
		_message_dialog.exclusive = true
		_message_dialog.min_size = Vector2i(320, 240)
		_message_dialog.ok_button_text = "Close"
		_previous_message_button = _message_dialog.add_button("Previous", false, "previous")
		_next_message_button = _message_dialog.add_button("Next", false, "next")
		var button_bar := _message_dialog.get_ok_button().get_parent()
		button_bar.move_child(_previous_message_button, 0)
		button_bar.move_child(_message_dialog.get_ok_button(), 1)
		button_bar.move_child(_next_message_button, 2)
		_message_dialog.custom_action.connect(_on_message_dialog_action)
		_message_dialog.window_input.connect(_on_message_dialog_input)
		var layout := VBoxContainer.new()
		_message_avatar = CharacterAvatar.new()
		_message_avatar.custom_minimum_size = Vector2(160, 160)
		_message_avatar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		layout.add_child(_message_avatar)
		_message_body = RichTextLabel.new()
		_message_body.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		_message_body.bbcode_enabled = false
		_message_body.selection_enabled = true
		_message_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_message_body.add_theme_font_size_override("normal_font_size", 20)
		_message_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		layout.add_child(_message_body)
		_message_dialog.add_child(layout)
		add_child(_message_dialog)
		_apply_dialog_style()
	_dialog_message_index = message_index
	_show_selected_message()
	_message_dialog.popup_centered_clamped(Vector2i(800, 600), 0.9)
	_message_body.scroll_to_line(0)
	_message_body.grab_focus()


func _show_selected_message() -> void:
	var message := _visible_messages[_dialog_message_index]
	var sender := str(message.get("sender", "?"))
	var timestamp := int(message.get("timestamp", 0))
	_dialog_agent_id = _find_agent_id_by_name(sender) if bool(message.get("is_agent", false)) else ""
	_message_dialog.title = tr("Team Chat — %s %s") % [sender, _format_time(timestamp)]
	_message_body.text = str(message.get("content", ""))
	_sync_dialog_avatar()
	_update_message_navigation()


func _update_message_navigation() -> void:
	_previous_message_button.disabled = _dialog_message_index == 0
	_next_message_button.disabled = _dialog_message_index == _visible_messages.size() - 1


func _on_message_dialog_action(action: StringName) -> void:
	if action == &"previous" and _dialog_message_index > 0:
		_dialog_message_index -= 1
	elif action == &"next" and _dialog_message_index < _visible_messages.size() - 1:
		_dialog_message_index += 1
	else:
		return
	_show_selected_message()


func _on_message_dialog_input(event: InputEvent) -> void:
	if not _message_dialog.visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_LEFT:
			_on_message_dialog_action(&"previous")
		KEY_RIGHT:
			_on_message_dialog_action(&"next")
		_:
			return
	_message_dialog.set_input_as_handled()


func _sync_dialog_avatar() -> void:
	if _message_avatar == null or _message_dialog == null:
		return
	var profile := ProfileStore.get_profile(_dialog_agent_id) if not _dialog_agent_id.is_empty() else null
	if profile == null:
		_message_avatar.visible = false
		return
	_message_avatar.visible = true
	_message_avatar.set_profile(profile)
	var state := str(AgentManager.get_session(_dialog_agent_id).get("state", "idle"))
	_message_avatar.set_state(state)


func _find_agent_id_by_name(sender: String) -> String:
	var lower := sender.to_lower()
	for agent_id in ProfileStore.profiles:
		var profile := ProfileStore.get_profile(agent_id)
		if profile != null and profile.name.to_lower() == lower:
			return agent_id
	return ""


func _show_copy_menu(sender: String, agent_id: String) -> void:
	if _copy_menu == null:
		_copy_menu = PopupMenu.new()
		_copy_menu.id_pressed.connect(_on_copy_menu_id)
		add_child(_copy_menu)
	_copy_menu.clear()
	_copy_menu.add_item("Copy message", 0)
	_reply_agent_id = agent_id
	if not agent_id.is_empty():
		var profile := ProfileStore.get_profile(agent_id)
		var who := profile.name if profile != null else sender
		_copy_menu.add_item(tr("Reply to %s") % who, 1)
	_copy_menu.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()), Vector2i()))


func _on_copy_menu_id(id: int) -> void:
	match id:
		0:
			DisplayServer.clipboard_set(_copy_content)
		1:
			_insert_reply_mention()


func _insert_reply_mention() -> void:
	if _reply_agent_id.is_empty():
		return
	var profile := ProfileStore.get_profile(_reply_agent_id)
	if profile == null:
		return
	var mention := "@%s " % profile.name.replace(" ", "_")
	var current := input_edit.text
	var caret := clampi(input_edit.caret_column, 0, current.length())
	var prefix := current.substr(0, caret)
	if not prefix.is_empty() and not prefix.ends_with(" "):
		prefix += " "
	var text := prefix + mention + current.substr(caret).trim_prefix(" ")
	input_edit.text = text
	input_edit.caret_column = (prefix + mention).length()
	input_edit.grab_focus()


func _on_input_changed(_new_text: String) -> void:
	var text := input_edit.text
	var caret := input_edit.caret_column
	if caret > text.length():
		caret = text.length()
	var before := text.substr(0, caret)
	var at := before.rfind("@")
	if at < 0:
		_hide_mention_menu()
		return
	var query := before.substr(at + 1)
	if query.contains(" ") or query.contains("\t"):
		_hide_mention_menu()
		return
	if _show_mention_menu(query):
		input_edit.grab_focus()


func _show_mention_menu(query: String) -> bool:
	if _mention_menu == null:
		_mention_menu = PopupMenu.new()
		_mention_menu.set_flag(Window.FLAG_NO_FOCUS, true)
		_mention_menu.id_pressed.connect(_on_mention_id_pressed)
		add_child(_mention_menu)
	_mention_menu.clear()
	_mention_tokens.clear()
	var q := query.to_lower()
	_add_mention_entry("all", "All agents", q)
	for agent_id in ProfileStore.profiles:
		var profile := ProfileStore.get_profile(agent_id)
		if profile != null:
			_add_mention_entry(profile.name.replace(" ", "_"), profile.name, q)
	if _mention_tokens.is_empty():
		_hide_mention_menu()
		return false
	if not _mention_menu.visible:
		var rect := input_edit.get_global_rect()
		_mention_menu.popup(Rect2i(Vector2i(rect.position.x, rect.end.y), Vector2i(int(rect.size.x), 0)))
	return true


func _add_mention_entry(token: String, label: String, query: String) -> void:
	if not query.is_empty() and not token.to_lower().contains(query) and not label.to_lower().contains(query):
		return
	var id := _mention_tokens.size()
	_mention_tokens.append(token)
	_mention_menu.add_item(label, id)


func _on_mention_id_pressed(id: int) -> void:
	if id < 0 or id >= _mention_tokens.size():
		return
	var token := _mention_tokens[id]
	var text := input_edit.text
	var caret := input_edit.caret_column
	if caret > text.length():
		caret = text.length()
	var before := text.substr(0, caret)
	var at := before.rfind("@")
	if at < 0:
		return
	var insert := "@%s " % token
	input_edit.text = text.substr(0, at) + insert + text.substr(caret)
	input_edit.caret_column = at + insert.length()
	input_edit.grab_focus()
	_hide_mention_menu()


func _hide_mention_menu() -> void:
	if _mention_menu != null and _mention_menu.visible:
		_mention_menu.hide()


func _on_send_pressed() -> void:
	_hide_mention_menu()
	var result := AgentManager.send_user_message(input_edit.text)
	if bool(result.get("accepted", false)):
		input_edit.clear()
		_set_attachment_status("")


func _on_attach_pressed() -> void:
	%AttachmentDialog.popup_centered_ratio(0.8)


func _on_attachment_selected(path: String) -> void:
	var result := AgentManager.send_user_attachment(path, input_edit.text)
	if bool(result.get("accepted", false)):
		input_edit.clear()
		var copied_paths: Array = result.get("copied_paths", [])
		_set_attachment_status(tr("Attachment sent to %d agent(s).") % copied_paths.size())
		return
	var error := str(result.get("error", "copy_failed"))
	var message := tr("Attachment could not be sent.")
	if error == "no_target":
		message = tr("Select an agent or mention one before attaching.")
	elif error == "file_not_found":
		message = tr("Selected file is no longer available.")
	_set_attachment_status(message, true)


func _set_attachment_status(message: String, is_error: bool = false) -> void:
	%AttachmentStatus.text = message
	%AttachmentStatus.visible = not message.is_empty()
	%AttachmentStatus.modulate = ThemeManager.color("danger") if is_error else ThemeManager.color("muted")


func _on_state_changed(agent_id: String, state: String) -> void:
	var profile := ProfileStore.get_profile(agent_id)
	if profile == null:
		return
	if state in TYPING_STATES:
		_typing[agent_id] = profile.name
	else:
		_typing.erase(agent_id)
	_update_typing_label()
	if _message_dialog != null and _message_dialog.visible and agent_id == _dialog_agent_id and _message_avatar != null:
		_message_avatar.set_state(state)


func _on_profile_deleted(agent_id: String) -> void:
	_typing.erase(agent_id)
	_update_typing_label()
	_build_filter_options()
	_populate_history()


func _on_profile_saved(_profile: AgentProfile) -> void:
	_build_filter_options()


func _update_typing_label() -> void:
	if _typing.is_empty():
		typing_label.text = ""
		typing_label.visible = false
		return
	var names := _typing.values()
	typing_label.text = tr("%s is working...") % names[0] if names.size() == 1 else tr("%d agents working...") % names.size()
	typing_label.visible = true


func _autoscroll() -> void:
	if _autoscroll_pending:
		return
	_autoscroll_pending = true
	await get_tree().process_frame
	_autoscroll_pending = false
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)


func _play_msg_sound() -> void:
	_msg_sound.stop()
	if SystemSettings.ui_sounds:
		_msg_sound.play()


func _on_settings_changed() -> void:
	if not SystemSettings.ui_sounds:
		_msg_sound.stop()
	_update_typing_label()


func _on_theme_changed() -> void:
	if _message_dialog != null:
		_apply_dialog_style()
	_populate_history()


func _apply_dialog_style() -> void:
	if _message_dialog == null:
		return
	var style := StyleBoxFlat.new()
	style.bg_color = ThemeManager.color("dialog")
	style.set_corner_radius_all(10)
	style.set_content_margin_all(18.0)
	_message_dialog.add_theme_stylebox_override("panel", style)


func _format_time(ts: int) -> String:
	if ts <= 0:
		return ""
	var dt := Time.get_datetime_dict_from_unix_time(int(ts / 1000.0))
	return "%02d:%02d" % [dt["hour"], dt["minute"]]
