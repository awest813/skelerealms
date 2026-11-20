extends "res://addons/gut/hook_script.gd"
## Give queued node deletion and navigation/physics server cleanup a bounded
## synchronization window before the CLI quits. Persistent leaks still fail the
## external verification gate; this does not suppress diagnostics or free orphans.

func run() -> void:
	for frame in 4:
		await gut.get_tree().physics_frame
		await gut.get_tree().process_frame
