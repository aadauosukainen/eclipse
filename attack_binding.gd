extends RefCounted

static func display_text() -> String:
	var bindings := PackedStringArray()
	for event in InputMap.action_get_events(&"attack"):
		var label := event.as_text()
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			label = "LMB"
		elif event is InputEventJoypadMotion and event.axis == JOY_AXIS_TRIGGER_RIGHT:
			label = "RT"
		elif event is InputEventKey:
			label = event.as_text_keycode()
			if event.physical_keycode != KEY_NONE:
				label = event.as_text_physical_keycode().trim_suffix(" (Physical)")
		if not bindings.has(label):
			bindings.append(label)
	return " / ".join(bindings)
