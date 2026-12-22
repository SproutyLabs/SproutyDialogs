@tool
extends SproutyDialogsBaseNode

# -----------------------------------------------------------------------------
# Sprouty Dialogs Randomizer Node
# -----------------------------------------------------------------------------
## Node to select a random output node in the dialog tree.
# -----------------------------------------------------------------------------

## Probability container template
@onready var _probability_scene := preload("res://addons/sprouty_dialogs/editor/components/probability_container.tscn")

## Repetitions value spin box
@onready var _repetitions_value: SpinBox = $Settings/Content/Repetitions/RepetitionsValue
## Round-robin toggle button
@onready var _round_robin_toggle: CheckButton = $Settings/Content/RoundRobinToggle
## Expand setting button
@onready var _expand_settings_button: Button = $Settings/Header/ExpandSettingsButton

## Flag to check if the error alert is displaying
var _displaying_error: bool = false
## Error alert to show when the locked probabilities exceed 100%
var _probability_error_alert: EditorSproutyDialogsAlert

## Collapse/Expand icons
var _collapse_up_icon = preload("res://addons/sprouty_dialogs/editor/icons/interactable/collapse-up.svg")
var _collapse_down_icon = preload("res://addons/sprouty_dialogs/editor/icons/interactable/collapse-down.svg")

## Repetitions for the randomizer node (for UndoRedo)
var _repetitions: float = -1.0


func _ready():
	super()
	tree_exiting.connect(_on_tree_exiting)
	_expand_settings_button.toggled.connect(_on_expand_settings_button_toggled)
	_repetitions_value.value_changed.connect(_on_repetitions_value_changed)
	_round_robin_toggle.toggled.connect(_on_round_robin_button_toggled)
	_expand_settings_button.button_pressed = false
	
	$AddOptionButton.pressed.connect(_on_add_option_button_pressed)
	$AddOptionButton.icon = get_theme_icon("Add", "EditorIcons")
	_on_expand_settings_button_toggled(_expand_settings_button.button_pressed)
	
	# The settings section is the first child, so the options start at index 1
	var options := _get_probability_options()
	if options.is_empty():
		_add_new_option(false)
	else:
		for option in options:
			option.update_option_index(option.get_index())
			_setup_option(option)

	while _get_probability_options().size() < 2:
		_add_new_option(false)
	_update_option_remove_buttons()
	_update_probabilities()
	
	# Configure the ports: input on the settings row, outputs on the options
	for child in get_children():
		var is_probability_slot := child is EditorSproutyDialogsProbabilityContainer
		set_slot(child.get_index(), false, 0, Color.WHITE, is_probability_slot, 0, Color.WHITE)
	set_slot(0, true, 0, Color.WHITE, false, 0, Color.WHITE)


#region === Node Data ==========================================================

func get_data() -> Dictionary:
	var dict := {}
	var to_nodes := get_output_connections()

	dict[name.to_snake_case()] = {
		"node_type": node_type,
		"node_index": node_index,
		"probabilities": [],
		"lock_states": [],
		"repetitions": _repetitions_value.value,
		"round_robin": _round_robin_toggle.button_pressed,
		"settings_expanded": _expand_settings_button.button_pressed,
		"to_node": to_nodes,
		"to_dialog": to_dialog,
		"offset": position_offset.round(),
		"size": size.round()
	}
	var data = dict[name.to_snake_case()]
	
	for child in get_children():
		if child is EditorSproutyDialogsProbabilityContainer:
			data["probabilities"].append(child.get_probability_value())
			data["lock_states"].append(child.get_lock_state())
	
	return dict


func set_data(dict: Dictionary) -> void:
	node_type = dict["node_type"]
	node_index = dict["node_index"]
	to_node = dict["to_node"]
	to_dialog = dict.get("to_dialog", "")
	position_offset = dict["offset"]
	size = dict["size"]

	load_probability_options(dict["probabilities"], dict["lock_states"])
	_expand_settings_button.button_pressed = dict.get("settings_expanded", false)
	_round_robin_toggle.button_pressed = dict.get("round_robin", false)
	_repetitions_value.value = dict.get("repetitions", -1)

#endregion


## Load probability options from data
func load_probability_options(probabilities: Array, lock_states: Array) -> void:
	var options := _get_probability_options()
	for option in probabilities.size():
		var prob_container: EditorSproutyDialogsProbabilityContainer
		if option < options.size():
			prob_container = options[option]
		else:
			prob_container = _add_new_option(false)
			options.append(prob_container)

		prob_container.set_probability_value(probabilities[option])
		prob_container.set_lock_state(lock_states[option])

	while options.size() < 2:
		options.append(_add_new_option(false))
	_update_option_remove_buttons()
	_update_probabilities()


## Get all probability options in the randomizer node
func _get_probability_options() -> Array[EditorSproutyDialogsProbabilityContainer]:
	var options: Array[EditorSproutyDialogsProbabilityContainer] = []
	for child in get_children():
		if child is EditorSproutyDialogsProbabilityContainer:
			options.append(child)
	return options


## Update the visibility of the remove buttons for each option
func _update_option_remove_buttons() -> void:
	var options := _get_probability_options()
	var can_remove_options := options.size() > 2
	for option in options:
		option.set_remove_button_visible(can_remove_options and option.option_index > 1)


## Create a new option for the randomizer node
func _new_option() -> EditorSproutyDialogsProbabilityContainer:
	var new_option = _probability_scene.instantiate()
	_setup_option(new_option)
	return new_option


## Set up an option signals and undo redo manager
func _setup_option(option: EditorSproutyDialogsProbabilityContainer) -> void:
	option.undo_redo = undo_redo
	option.probability_changed.connect(_on_probability_value_changed)
	option.lock_toggled.connect(_on_lock_toggled)
	option.option_removed.connect(_on_option_removed)
	option.modified.connect(modified.emit)
	option.resized.connect(_on_option_resized)


## Keep the node size adjusted when a option is resized
func _on_option_resized() -> void:
	position_offset.y += 0.01
	_on_resized()


## Add a new option to the randomizer node
func _add_new_option(update_probabilities: bool = true) -> EditorSproutyDialogsProbabilityContainer:
	var new_option = _new_option()
	var option_index = get_child_count() - 1
	
	add_child(new_option, true)
	move_child(new_option, option_index)
	new_option.update_option_index(option_index)
	
	# Add slot to connect the option
	set_slot(option_index, false, 0, Color.WHITE, true, 0, Color.WHITE)
	_update_option_remove_buttons()
	if update_probabilities:
		_update_probabilities()
	if _round_robin_toggle.button_pressed:
		_update_probabilities_visibility(false)
	return new_option


## Add an option at a given index
func _add_option_at_index(
		index: int,
		new_option: EditorSproutyDialogsProbabilityContainer,
		update_probabilities: bool = true
	) -> void:
	add_child(new_option, true)
	move_child(new_option, index)
	new_option.update_option_index(index)

	# Add a new slot
	set_slot(get_child_count() - 2, false, 0, Color.WHITE, true, 0, Color.WHITE)

	# Update the following options to the new one, by moving them downwards
	var options = get_children().filter(func(c): return c is EditorSproutyDialogsProbabilityContainer)
	options.reverse()
	var parent = get_parent()
	for option in options:
		if option.get_index() >= index:
			option.update_option_index(option.get_index())
			if parent and parent.has_method("get_node_output_connections"):
				# Get the connections on previous port and move them to current port
				var prev_connections = parent.get_node_output_connections(name, option.get_index() - 1)
				parent.disconnect_node_on_port(name, option.get_index() - 1) # Remove old connections
				for connection in prev_connections: # Update to new connections
					parent.connect_node(name, option.get_index(),
						connection["to_node"], connection["to_port"])

	_update_option_remove_buttons()
	_on_resized() # Resize container vertically
	if update_probabilities:
		_update_probabilities()


## Remove a option at a given index
func _remove_option(index: int, update_probabilities: bool = true) -> void:
	if _get_probability_options().size() <= 2:
		return

	var parent = get_parent()
	for child in get_children():
		# Update the following options to the removed one, by moving them upwards
		if child is EditorSproutyDialogsProbabilityContainer and child.get_index() >= index:
			child.update_option_index(child.get_index() - 1)
			if parent and parent.has_method("get_node_output_connections"):
				# Get the connections on next port and move them to current port
				var next_connections = parent.get_node_output_connections(name, child.get_index())
				parent.disconnect_node_on_port(name, child.get_index() - 1) # Remove old connections
				for connection in next_connections: # Update to new connections
					parent.connect_node(name, child.get_index() - 1,
						connection["to_node"], connection["to_port"])
	
	remove_child(get_child(index))

	# Remove the last remaining port
	set_slot(get_child_count() - 1, false, 0, Color.WHITE, false, 0, Color.WHITE)
	_update_option_remove_buttons()
	_on_resized() # Resize container vertically
	if update_probabilities:
		_update_probabilities()


## Handle when the add option button is pressed
func _on_add_option_button_pressed() -> void:
	_add_new_option()
	modified.emit(true)

	# --- UndoRedo ---------------------------------------------------------
	undo_redo.create_action("Add Randomizer Option")
	undo_redo.add_do_method(self, "_add_new_option")
	undo_redo.add_undo_method(self, "_remove_option", get_child_count() - 2)
	undo_redo.add_do_method(self, "emit_signal", "modified", true)
	undo_redo.add_undo_method(self, "emit_signal", "modified", false)
	undo_redo.commit_action(false)
	# ----------------------------------------------------------------------


## Handle when an option is removed
func _on_option_removed(index: int) -> void:
	if _get_probability_options().size() <= 2:
		return

	var parent = get_parent()
	var temp_connections = parent.get_node_output_connections(name, index - 1) if parent and parent.has_method("get_node_output_connections") else []
	var temp_node = get_child(index)
	_remove_option(index)
	modified.emit(true)
	
	# --- UndoRedo ---------------------------------------------------------
	undo_redo.create_action("Remove Randomizer Option")
	undo_redo.add_do_method(self, "_remove_option", index)
	undo_redo.add_undo_method(self, "_add_option_at_index", index, temp_node)
	if temp_connections.size() > 0 and parent != null: # Restore connections if there were any
		undo_redo.add_undo_method(parent, "connect_node", name, index - 1,
				temp_connections[0]["to_node"], temp_connections[0]["to_port"])
	
	undo_redo.add_do_method(self, "emit_signal", "modified", true)
	undo_redo.add_undo_method(self, "emit_signal", "modified", false)
	undo_redo.commit_action(false)
	# ----------------------------------------------------------------------


## Handle when a probability value changes
func _on_probability_value_changed(_value: float) -> void:
	_update_probabilities()


## Handle when a option lock toggle changes
func _on_lock_toggled(locked: bool, option: EditorSproutyDialogsProbabilityContainer) -> void:
	var temp_value = option.get_probability_value()
	_update_probabilities()
	modified.emit(true)

	# --- UndoRedo ---------------------------------------------------------
	undo_redo.create_action("Toggle Probability Lock")
	undo_redo.add_do_method(option, "set_lock_state", locked)
	undo_redo.add_undo_method(option, "set_lock_state", not locked)
	undo_redo.add_do_method(option, "set_probability_value", option.get_probability_value())
	undo_redo.add_undo_method(option, "set_probability_value", temp_value)
	undo_redo.add_do_method(self, "_update_probabilities")
	undo_redo.add_undo_method(self, "_update_probabilities")
	undo_redo.add_do_method(self, "emit_signal", "modified", true)
	undo_redo.add_undo_method(self, "emit_signal", "modified", false)
	undo_redo.commit_action(false)
	# ----------------------------------------------------------------------


## Calculate and update the probabilities of the unlocked options
func _update_probabilities() -> void:
	var options: Array[EditorSproutyDialogsProbabilityContainer] = []
	var unlocked_options: Array[EditorSproutyDialogsProbabilityContainer] = []
	var locked_sum := 0.0

	for child in get_children():
		if child is EditorSproutyDialogsProbabilityContainer:
			var option: EditorSproutyDialogsProbabilityContainer = child
			options.append(option)
			if option.get_lock_state():
				locked_sum += option.get_probability_value() * 100.0
			else:
				unlocked_options.append(option)

	# Locked options cannot exceed the total probability
	# The 0.001 is to account for floating point precision errors
	if locked_sum > 100.0 + 0.001:
		_show_probability_error(options)
		return

	_clear_probability_error(options)

	# All options are locked, so there is nothing to recalculate
	if unlocked_options.is_empty():
		return

	# Distribute the remaining probability equally between the unlocked options
	var remaining: float = max(100.0 - locked_sum, 0.0)
	var per_option := remaining / unlocked_options.size()
	var assigned := 0.0

	for index in unlocked_options.size():
		var value := per_option
		if index == unlocked_options.size() - 1:
			value = remaining - assigned # Keep the total probability at 100%
		value = snappedf(maxf(value, 0.0), 0.01)
		assigned += value
		unlocked_options[index].set_probability_value(value / 100.0)


## Show the error alert and mark the locked options with the error style
func _show_probability_error(options: Array[EditorSproutyDialogsProbabilityContainer]) -> void:
	for option in options:
		option.set_error_style(option.get_lock_state())

	var parent = get_parent()
	if parent != null and "alerts" in parent and parent.alerts != null:
		var message := "Randomizer Node #" + str(node_index) \
				+" locked probabilities sum more than 100%"
		if _probability_error_alert == null:
			_probability_error_alert = parent.alerts.show_alert(message, 0)
		else:
			parent.alerts.focus_alert(_probability_error_alert)
	_displaying_error = true


## Hide the error alert and remove the error style from the options
func _clear_probability_error(options: Array[EditorSproutyDialogsProbabilityContainer]) -> void:
	for option in options:
		option.set_error_style(false)

	if _displaying_error:
		var parent = get_parent()
		if parent != null and "alerts" in parent and parent.alerts != null \
				and _probability_error_alert:
			parent.alerts.hide_alert(_probability_error_alert)
		_probability_error_alert = null
		_displaying_error = false


## Hide active error alert on node destroy
func _on_tree_exiting() -> void:
	var parent = get_parent()
	if parent != null and "alerts" in parent and parent.alerts != null \
			and _probability_error_alert:
		parent.alerts.hide_alert(_probability_error_alert)
	_probability_error_alert = null


## Handle the expand settings button pressed signal
func _on_expand_settings_button_toggled(toggled_on: bool) -> void:
	$Settings/Content.visible = toggled_on
	if toggled_on:
		_expand_settings_button.icon = _collapse_up_icon
	else:
		_expand_settings_button.icon = _collapse_down_icon
	_on_resized()


## Handle when the repetitions value is changed
func _on_repetitions_value_changed(value: float) -> void:
	value = max(value, -1.0) # Ensure the value is not less than -1
	if _repetitions == value:
		return
	var temp = _repetitions
	_repetitions = value
	modified.emit(true)

	# --- UndoRedo ---------------------------------------------------------
	undo_redo.create_action("Edit Randomizer Repetitions")
	undo_redo.add_do_property(self, "_repetitions_value", value)
	undo_redo.add_undo_property(self, "_repetitions_value", temp)
	undo_redo.add_do_method(self, "emit_signal", "modified", true)
	undo_redo.add_undo_method(self, "emit_signal", "modified", false)
	undo_redo.commit_action(false)
	# ----------------------------------------------------------------------


## Handle when the round robin button is toggled
func _on_round_robin_button_toggled(toggled_on: bool) -> void:
	_update_probabilities_visibility(not toggled_on)
	modified.emit(true)

	# --- UndoRedo ---------------------------------------------------------
	undo_redo.create_action("Toggle Randomizer Round-robin")
	undo_redo.add_do_method(_round_robin_toggle, "set_pressed_no_signal", toggled_on)
	undo_redo.add_undo_method(_round_robin_toggle, "set_pressed_no_signal", not toggled_on)
	undo_redo.add_do_method(self, "_update_probabilities_visibility", not toggled_on)
	undo_redo.add_undo_method(self, "_update_probabilities_visibility", toggled_on)
	undo_redo.add_do_method(self, "emit_signal", "modified", true)
	undo_redo.add_undo_method(self, "emit_signal", "modified", false)
	undo_redo.commit_action(false)
	# ----------------------------------------------------------------------


## Update the visibility of the probability fields
func _update_probabilities_visibility(visible: bool) -> void:
	for option in get_children():
		if option is EditorSproutyDialogsProbabilityContainer:
			option.set_probability_field_visible(visible)
