class_name AudioFeedbackTest
extends SceneTree

var _failed: int = 0
var _audio: AudioManager = null

func _initialize():
	_run.call_deferred()

func _check(in_ok: bool, in_label: String):
	if not in_ok:
		_failed += 1
	print(in_label, " ok=", in_ok)

func _run():
	var scene := Node.new()
	root.add_child(scene)
	var button := Button.new()
	scene.add_child(button)
	_audio = AudioManager.new()
	scene.add_child(_audio)
	_audio.bind_buttons()
	_audio.bind_buttons()
	button.pressed.emit()
	await process_frame
	_check(_audio._ui_players[0].stream == AudioLibrary.get_sfx(&"ui_click"), "button has default click")
	_check(not _audio._ui_players[1].stream, "binding twice plays once")
	var research := Button.new()
	scene.add_child(research)
	research.pressed.connect(_audio.play_sfx.bind(&"ui_select"))
	research.pressed.emit()
	await process_frame
	_check(_audio._ui_players[0].stream == AudioLibrary.get_sfx(&"ui_select") or _audio._ui_players[1].stream == AudioLibrary.get_sfx(&"ui_select"), "explicit selection overrides click")
	_check(not _audio._ui_players[2].stream, "no extra click on research")
	_audio.play_sfx_at(&"cannon_fire", Vector3.ZERO)
	_audio.play_sfx_at(&"cannon_fire", Vector3.ZERO)
	_check(_audio._world_players[0].stream and not _audio._world_players[1].stream, "same-frame volley has one attack")
	for group: StringName in AudioLibrary._VARIANT_COUNTS:
		var previous: AudioStream = null
		var distinct := true
		for i: int in 32:
			var sample := AudioLibrary.get_sfx(group)
			if not sample or previous == sample:
				distinct = false
			previous = sample
		_check(distinct, "%s avoids consecutive repeats" % group)
	scene.queue_free()
	await process_frame
	print("RESULT failed=", _failed)
	quit(_failed)
