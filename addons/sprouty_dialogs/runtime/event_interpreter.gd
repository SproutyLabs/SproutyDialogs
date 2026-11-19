class_name SproutyDialogsEventInterpreter
extends Node

# -----------------------------------------------------------------------------
# Sprouty Dialogs Event Interpreter
# -----------------------------------------------------------------------------
## Node that process the event nodes of a dialog tree from the Sprouty Dialogs plugin.
##
## This node is used by the [DialogPlayer] to process the nodes of a dialog tree.
## You should not need to use this node directly.[br]
##
## The processors can be access by the [param node_processors] dictionary, that
## is used by the [DialogPlayer] to process the nodes by their type.
# -----------------------------------------------------------------------------

## Emitted when a node is processed and is ready to continue to the next node.
signal continue_to_node(to_node: String)
## Emitted when a dialogue node was processed.
signal dialogue_processed(
	character_name: String,
	translated_name: String,
	portrait: String,
	dialog_data: Dictionary,
	next_node: String
)
## Emitted when a options node was processed.
signal options_processed(options: Array, next_nodes: Array, option_keys: Array, disabled_flags: Array)
## Emitted when a signal node was processed.
signal signal_processed(signal_id: String, args: Array, next_node: String)
## Emitted when a jump node was processed.
signal jump_to_node(
	start_node: String,
	start_id: String,
	return_node: String,
	dialog_data: SproutyDialogsDialogueData
)

## Node processors reference dictionary.
## This dictionary maps the node type to its processing method.
## You can call the processors from this dictionary.
var node_processors: Dictionary = {
	"start_node": _process_start,
	"dialogue_node": _process_dialogue,
	"options_node": _process_options,
	"condition_node": _process_condition,
	"set_variable_node": _process_set_variable,
	"call_method_node": _process_call_method,
	"signal_node": _process_signal,
	"wait_node": _process_wait,
	"jump_to_node": _process_jump_to,
	"randomizer_node": _process_randomizer,
}
## # If true, will print debug messages to the console
var print_debug: bool = true

## Tracks the last option selected by each randomizer node,
## grouped by the start ID of the dialogue they belong to.
var _randomizer_last_index: Dictionary = {}
## Tracks consecutive repetitions of the last option selected by each randomizer node.
var _randomizer_repetition_count: Dictionary = {}

# Sprouty dialogs manager reference
@onready var _sprouty_dialogs: SproutyDialogsManager = get_node("/root/SproutyDialogs")


func _process_start(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing start node...")
	continue_to_node.emit(node_data.to_node[0])


func _process_dialogue(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing dialogue node...")

	# Get the translated dialog and parse variables
	var dialog = SproutyDialogsTranslationManager.get_translated_dialog(
			node_data["dialog_key"], get_parent().get_dialog_data())
	var parser: SproutyDialogsTagsParser = SproutyDialogsTagsParser.new(dialog, _sprouty_dialogs.Variables)
#	dialog = parser.bbcode_text

	# Get the translated character name
	var character_data = get_parent().get_character_data(node_data["character"])
	var display_name = ""
	var portrait = node_data["portrait"]

	if character_data:
		display_name = SproutyDialogsTranslationManager.get_translated_character_name(
				node_data["character"], character_data)
		display_name = _sprouty_dialogs.Variables.parse_variables(display_name)

		if portrait.is_empty(): # Use default portrait
			portrait = character_data.default_portrait

	dialogue_processed.emit(node_data["character"], display_name,
			portrait, parser.dialog_data, node_data["to_node"][0])


func _process_options(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing options node...")

	var filtered_options: Array = []
	var filtered_next_nodes: Array = []
	var filtered_option_keys: Array = []
	var disabled_flags: Array = []
	var options_conditions: Array = node_data.get("options_conditions", [])

	for i in range(node_data.options_keys.size()):
		var key = node_data.options_keys[i]
		var option_text = _sprouty_dialogs.Variables.parse_variables(
			SproutyDialogsTranslationManager.get_translated_dialog(
				key, get_parent().get_dialog_data()
			)
		)

		var condition_data: Dictionary = {}
		if i < options_conditions.size() and options_conditions[i] is Dictionary:
			condition_data = options_conditions[i].duplicate(true)

		var show_option := true
		var disable_option := false

		if not condition_data.is_empty() and condition_data.get("enabled", false):
			var result = _sprouty_dialogs.Variables.get_comparison_result(
				condition_data.get("first_var", {}),
				condition_data.get("second_var", {}),
				condition_data.get("operator", OP_EQUAL)
			)

			var condition_met = result == true
			var visibility = int(condition_data.get("visibility", 0))

			if not condition_met:
				if visibility == 0:
					show_option = false
				else:
					show_option = true
					disable_option = true

		if show_option:
			filtered_options.append(option_text)
			filtered_next_nodes.append(node_data.to_node[i])
			filtered_option_keys.append(key)
			disabled_flags.append(disable_option)

	options_processed.emit(
		filtered_options,
		filtered_next_nodes,
		filtered_option_keys,
		disabled_flags
	)


func _process_condition(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing condition node...")
	var comparison_result = _sprouty_dialogs.Variables.get_comparison_result(
		node_data.first_var, # First variable data
		node_data.second_var, # Second variable data
		node_data.operator # Comparison operator
	)
	if comparison_result: # If is true, continue to the first connection
		continue_to_node.emit(node_data.to_node[0])
	else: # If is false, continue to the second connection
		continue_to_node.emit(node_data.to_node[1])


func _process_set_variable(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing set variable node...")
	var variable = _sprouty_dialogs.Variables.get_variable(node_data.var_name)
	if variable == null: # If the variable is not found, print an error and return
		printerr("[Sprouty Dialogs] Cannot set variable '" + node_data.var_name + "' not found. " +
			"Please check if the variable exists in the Variables Manager or in the autoloads.")
		return
	var assignment_result = _sprouty_dialogs.Variables.get_assignment_result(
		node_data.var_type, # Variable type
		node_data.operator, # Assignment operator
		variable, # Current variable value
		node_data.new_value # New value to assign
	)
	_sprouty_dialogs.Variables.set_variable(node_data.var_name, assignment_result)
	continue_to_node.emit(node_data.to_node[0])


func _process_call_method(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing call method node...")
	if node_data.autoload == "":
		push_warning("[Sprouty Dialogs] Call Method Node #" + str(node_data.node_index)
				+ " does not have an autoload assigned to call a method from it.")
		continue_to_node.emit(node_data.to_node[0])
		return
	
	var autoload = get_tree().root.get_node_or_null(node_data.autoload)
	if autoload:
		if autoload.has_method(node_data.method):
			var args = SproutyDialogsVariableUtils.get_array_from_data(node_data.parameters)
			autoload.callv(node_data.method, args)
		else:
			printerr("[Sprouty Dialogs] Method '" + node_data.method + "' not found in '" +
					node_data.autoload + "' autoload. Check that the method exist.")
	else:
		printerr("[Sprouty Dialogs] Autoload '" + node_data.autoload + "' not found. "
				+ "Make sure the autoload is registered in Project > Project Settings > Globals > Autoload.")
	
	continue_to_node.emit(node_data.to_node[0])


func _process_signal(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing signal node...")

	if node_data.has("signal_argument"): # Old signal node support
		node_data["signal_id"] = node_data["signal_argument"]
		node_data["extra_args"] = []
	
	var args = SproutyDialogsVariableUtils.get_array_from_data(node_data.extra_args)
	get_parent().signal_event.emit(node_data.signal_id, args)
	continue_to_node.emit(node_data.to_node[0])


func _process_wait(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing wait node...")
	var close_dialog: bool = node_data.get("close_dialog", false)
	var wait_time: float = node_data.get("wait_time", 0.0)
	get_parent().wait_started.emit(wait_time, close_dialog)

	var dialog_box = get_parent().get_current_dialog_box()

	if dialog_box != null:
		if close_dialog: # Close the dialog box
			dialog_box.stop_dialog(true)
		else: # Stop the dialog, but keeps the dialog box visible
			dialog_box.stop_dialog()
			dialog_box.show()
	
	await get_tree().create_timer(wait_time).timeout
	get_parent().wait_ended.emit()
	continue_to_node.emit(node_data.to_node[0])


func _process_jump_to(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing jump to node...")

	var target_id := str(node_data.get("to_id", "")).to_upper()
	var return_node := "END"
	if node_data.has("to_node") and node_data["to_node"].size() > 0:
		return_node = node_data["to_node"][0]
	var dialog_data: SproutyDialogsDialogueData = get_parent().get_dialog_data()

	# Handle when jump to another dialogue file
	if node_data.get("jump_to_dialogue", false):
		var dialogue_path = SproutyDialogsReferenceUtils.get_reference_path_from_uid(
				node_data.get("to_dialogue_uid", -1), str(node_data.get("to_dialogue_path", "")))
		if ResourceLoader.exists(dialogue_path):
			dialog_data = load(dialogue_path)
		else:
			push_warning("[Sprouty Dialogs] Jump To Node #" + str(node_data.node_index)
			+ " cannot find the dialogue file '" + str(node_data.get("to_dialogue_path", ""))
			+ "' to jump to.")
			continue_to_node.emit(return_node)
			return

	if target_id.is_empty() or dialog_data == null:
		push_warning("[Sprouty Dialogs] Jump To Node #" + str(node_data.node_index)
			+ " does not have a valid target ID.")
		continue_to_node.emit(return_node)
		return

	if not dialog_data.graph_data.has(target_id):
		push_warning("[Sprouty Dialogs] Jump To Node #" + str(node_data.node_index)
			+ " cannot find dialog branch '" + target_id + "'.")
		continue_to_node.emit(return_node)
		return

	var start_node := ""
	for node_name in dialog_data.graph_data[target_id].keys():
		if dialog_data.graph_data[target_id][node_name].get("node_type", "") == "start_node":
			start_node = node_name
			break

	if start_node.is_empty():
		push_warning("[Sprouty Dialogs] Jump To Node #" + str(node_data.node_index)
			+ " cannot find a start node for dialog branch '" + target_id + "'.")
		continue_to_node.emit(return_node)
		return

	jump_to_node.emit(start_node, target_id, return_node, dialog_data)


func _process_randomizer(node_data: Dictionary) -> void:
	if print_debug: print("[Sprouty Dialogs] Processing randomizer node...")

	var probabilities: Array = node_data.get("probabilities", [])
	var to_nodes: Array = node_data.get("to_node", [])
	var round_robin: bool = node_data.get("round_robin", false)
	var option_count := to_nodes.size()
	if not round_robin:
		option_count = mini(probabilities.size(), option_count)

	if option_count < 2:
		push_warning("[Sprouty Dialogs] Randomizer Node #" + str(node_data.get("node_index", 0))
				+ " does not have enough options (at least 2). Continuing to the first output.")
		continue_to_node.emit(to_nodes[0] if to_nodes.size() > 0 else "END")
		return

	var repetitions: int = int(node_data.get("repetitions", -1))
	var node_name := str(node_data.get("node_type", "randomizer_node")) + "_" \
			+ str(node_data.get("node_index", 0))
	var start_id := ""
	if get_parent() and get_parent().has_method("get_start_id"):
		start_id = get_parent().get_start_id()

	# Track the last selected index for this randomizer node and start ID
	if not _randomizer_last_index.has(start_id):
		_randomizer_last_index[start_id] = {}
	var last_indices: Dictionary = _randomizer_last_index[start_id]
	var has_last_index: bool = last_indices.has(node_name)
	var last_index: int = int(last_indices.get(node_name, -1))
	if not _randomizer_repetition_count.has(start_id):
		_randomizer_repetition_count[start_id] = {}
	var repetition_counts: Dictionary = _randomizer_repetition_count[start_id]
	var repetition_count: int = int(repetition_counts.get(node_name, 0))

	# If round robin is enabled, select the next option in a circular manner
	if round_robin:
		var selected_index := (last_index + 1) % option_count
		repetition_counts[node_name] = 0
		last_indices[node_name] = selected_index
		continue_to_node.emit(to_nodes[selected_index])
		return

	# Once the repetition limit is reached, filter out the last selected option
	var available_options: Array[int] = []
	for index in option_count:
		if repetitions < 0 or not has_last_index or index != last_index \
				or repetition_count < repetitions:
			available_options.append(index)
	if available_options.is_empty():
		available_options.append_array(range(option_count))

	# Calculate the total probability of the available options
	var total_probability := 0.0
	for index in available_options:
		total_probability += maxf(float(probabilities[index]), 0.0)

	if total_probability <= 0.0:
		push_warning("[Sprouty Dialogs] Randomizer Node #" + str(node_data.get("node_index", 0))
				+ " does not have valid probabilities. Continuing to the first output.")

	# Calculate a random value and select an option based on the probabilities
	var selected_index: int
	var random_value := randf() * total_probability
	var accumulated_probability := 0.0
	for index in available_options:
		accumulated_probability += maxf(float(probabilities[index]), 0.0)
		if random_value <= accumulated_probability:
			selected_index = index
			break

	# Update the last selected index and repetition count
	if has_last_index and selected_index == last_index:
		repetition_counts[node_name] = repetition_count + 1
	else:
		repetition_counts[node_name] = 0
	last_indices[node_name] = selected_index
	continue_to_node.emit(to_nodes[selected_index])
