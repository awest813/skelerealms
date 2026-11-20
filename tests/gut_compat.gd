extends RefCounted
## Newer GUT versions require explicitly consuming expected error diagnostics.
## Older runners lack these assertions, so preserve their existing behavior.

static func push_errors(test:Node, count:int) -> void:
	if test.has_method("assert_push_error_count"):
		test.call("assert_push_error_count", count)

static func engine_errors(test:Node, count:int) -> void:
	if test.has_method("assert_engine_error_count"):
		test.call("assert_engine_error_count", count)
