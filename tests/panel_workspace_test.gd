extends Node


func _ready() -> void:
	var original_profiles := ProfileStore.profiles
	var original_sessions: Dictionary = AgentManager.sessions.duplicate(true)
	var ok := true
	ProfileStore.profiles = {}
	var profile := AgentProfile.new()
	profile.id = "w"
	profile.name = "w"
	profile.project = "/project/w"
	ProfileStore.profiles["w"] = profile
	var panel := load("res://scenes/ui/agents_panel.tscn").instantiate() as AgentsPanel
	add_child(panel)
	await get_tree().process_frame
	var card: Control = panel._cards["w"]
	var row := card.get_child(0) as HBoxContainer
	var name_label := row.get_child(1).get_child(0) as Label
	ok = ok and name_label.text == "w - w"
	ok = ok and str(name_label.tooltip_text) == "/project/w"
	AgentManager.sessions["w"] = {"opencode_session": "ses_w"}
	AgentManager._set_workspace("w", "/other/repo")
	ok = ok and name_label.text == "w - repo"
	ok = ok and str(name_label.tooltip_text) == "/other/repo"
	ok = ok and AgentManager.get_workspace("w") == "/other/repo"
	AgentManager._set_workspace("w", "/other/repo")
	ok = ok and name_label.text == "w - repo"
	# Empty workspace values are ignored.
	AgentManager.sessions["w"]["workspace"] = ""
	var changed := false
	var listener := func(_agent_id: String, _workspace: String) -> void:
		changed = true
	EventBus.agent_workspace_changed.connect(listener, CONNECT_ONE_SHOT)
	AgentManager._set_workspace("w", "")
	ok = ok and not changed
	ok = ok and AgentManager.get_workspace("w") == "/project/w"
	# No session state at all falls back to the profile project.
	AgentManager.sessions["w"] = {}
	ok = ok and AgentManager.get_workspace("w") == "/project/w"
	# Lifecycle reset notifies the panel and reverts to the profile project.
	AgentManager.sessions["w"] = {"opencode_session": "ses_w", "workspace": "/other/repo"}
	AgentManager._emit_workspace("w")
	ok = ok and name_label.text == "w - w"
	panel.queue_free()
	AgentManager.sessions = original_sessions
	ProfileStore.profiles = original_profiles
	print("[WORKSPACE_TEST] RESULT=", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
