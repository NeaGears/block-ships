extends Node

const SAMPLE_RATE: float = 22050.0

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _grav_hold_timer: float = 0.0
# Состояния систем (управляются из main.gd, ship.gd, multitool.gd)
var is_in_cockpit: bool = false
var is_grav_grabbing: bool = false    # Включай в true при работе гравизахвата ("Звук Солнца")
var mining_ratio: float = 0.0
var mining_entity: bool = false
var engine_load: float = 0.0
var power_satisfaction: float = 1.0
var nearest_parasite_dist: float = 999.0

# Фазы осцилляторов
var _phase_lfo1: float = 0.0
var _phase_lfo2: float = 0.0
var _phase_voyager1: float = 0.0
var _phase_voyager2: float = 0.0
var _phase_sun1: float = 0.0
var _phase_sun2: float = 0.0
var _phase_sun3: float = 0.0
var _phase_tool: float = 0.0
var _phase_engine: float = 0.0
var _phase_bio: float = 0.0
var _bio_pulse_timer: float = 0.0

# Сглаживающие фильтры и огибающая гравизахвата
var _lp_noise_sun: float = 0.0
var _lp_noise_space: float = 0.0
var _grav_env: float = 0.0

var _chirps: Array[Dictionary] = []

func _ready() -> void:
	_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = SAMPLE_RATE
	gen.buffer_length = 0.08
	_player.stream = gen
	_player.volume_db = -6.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback()

func _process(delta: float) -> void:
	if _playback == null:
		return

	# Плавное нарастание и затухание звука Солнца при гравизахвате
	if _grav_hold_timer > 0.0:
		_grav_hold_timer -= delta
	var target_grav: float = 1.0 if (is_grav_grabbing or _grav_hold_timer > 0.0) else 0.0
	_grav_env = move_toward(_grav_env, target_grav, delta * 4.5)

	_update_parasite_proximity(delta)
	_fill_audio_buffer()

func _update_parasite_proximity(delta: float) -> void:
	_bio_pulse_timer += delta
	var min_d := 999.0
	var focus := Vector3.ZERO

	for p: Node3D in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(p):
			focus = p.global_position
			break

	for enemy: Node3D in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(enemy):
			min_d = minf(min_d, focus.distance_to(enemy.global_position))

	nearest_parasite_dist = min_d

# --- ПУБЛИЧНЫЕ МЕТОДЫ И ПРЕСЕТЫ ---

func trigger_em_pulse(start_freq: float, end_freq: float, duration: float, volume: float = 0.35, noise_mix: float = 0.1) -> void:
	_chirps.append({
		"f0": start_freq,
		"f1": end_freq,
		"dur": maxf(duration, 0.01),
		"t": 0.0,
		"vol": volume,
		"noise": noise_mix,
		"phase": 0.0
	})

# Магнитосферный свист "Галилео" (Whistler) для подбора лута
func play_loot_pickup() -> void:
	# Основной чистый сигнал (как на 00:07-00:08 записи)
	trigger_em_pulse(135.0, 140.0, 0.12, 0.15, 0.02)
	# Мягкий обертон для объёма
	trigger_em_pulse(980.0, 1020.0, 0.25, 0.28, 0.0)

func play_block_place() -> void:
	trigger_em_pulse(180.0, 68.0, 0.12, 0.4, 0.25)

func play_block_break() -> void:
	trigger_em_pulse(150, 55.0, 0.22, 0.45, 0.45)

func play_damage_hit() -> void:
	trigger_em_pulse(135.0, 34.0, 0.25, 0.6, 0.2)

# --- СИНТЕЗ ПОТОКА ---
func _fill_audio_buffer() -> void:
	var frames_available := _playback.get_frames_available()
	if frames_available <= 0:
		return

	var dt := 1.0 / SAMPLE_RATE

	for _i in range(frames_available):
		var sample := 0.0
		var raw_white := randf_range(-1.0, 1.0)

		# Медленные модуляторы (LFO) для живого "дыхания" эфира
		_phase_lfo1 = fmod(_phase_lfo1 + 0.17 * dt, 1.0)
		_phase_lfo2 = fmod(_phase_lfo2 + 0.063 * dt, 1.0)
		var lfo1 := sin(_phase_lfo1 * TAU)
		var lfo2 := sin(_phase_lfo2 * TAU)

		# 1. ПЛАЗМЕННЫЕ ВОЛНЫ "ВОЯДЖЕРА" (фоновый эфир космоса)
		var v_freq1 := 148.0 + lfo1 * 28.0 + lfo2 * 15.0
		var v_freq2 := 221.5 - lfo1 * 19.0 + lfo2 * 22.0
		_phase_voyager1 = fmod(_phase_voyager1 + v_freq1 * dt, 1.0)
		_phase_voyager2 = fmod(_phase_voyager2 + v_freq2 * dt, 1.0)

		_lp_noise_space = lerpf(_lp_noise_space, raw_white, 0.04)
		var voyager_chorus := (sin(_phase_voyager1 * TAU) * 0.025) + (sin(_phase_voyager2 * TAU) * 0.018)
		sample += voyager_chorus + (_lp_noise_space * 0.06)

		# 2. ЗВУК СОЛНЦА (SOHO) — ДЛЯ ГРАВИЗАХВАТА (is_grav_grabbing)
		if _grav_env > 0.001:
			var f_sun1 := 48.0 + lfo1 * 2.5
			var f_sun2 := 72.3 + lfo2 * 3.2
			var f_sun3 := 96.7 - lfo1 * 1.8
			_phase_sun1 = fmod(_phase_sun1 + f_sun1 * dt, 1.0)
			_phase_sun2 = fmod(_phase_sun2 + f_sun2 * dt, 1.0)
			_phase_sun3 = fmod(_phase_sun3 + f_sun3 * dt, 1.0)

			_lp_noise_sun = lerpf(_lp_noise_sun, raw_white, 0.015)

			var sun_drone := (
				sin(_phase_sun1 * TAU) * 0.24 +
				sin(_phase_sun2 * TAU) * 0.16 +
				sin(_phase_sun3 * TAU) * 0.09 +
				_lp_noise_sun * 0.35
			)
			sample += sun_drone * _grav_env

		# 3. ЭМ-ПОЛЕ КОРАБЛЯ В КОКПИТЕ
		if is_in_cockpit:
			var reactor_freq := 62.0 + engine_load * 50.0
			if power_satisfaction < 0.99:
				reactor_freq *= (0.78 + 0.22 * sin(_phase_lfo1 * TAU * 22.0))
			_phase_engine = fmod(_phase_engine + reactor_freq * dt, 1.0)
			var hum := sin(_phase_engine * TAU) * 0.11 + sin(_phase_engine * TAU * 2.0) * 0.035
			sample += hum * (0.4 + engine_load * 0.6)

		# 4. ЛУЧ МУЛЬТИТУЛА
		if mining_ratio > 0.0:
			var tool_freq := 130.0 + mining_ratio * 135.0
			if mining_entity:
				tool_freq = 50.0 + sin(_phase_lfo1 * TAU * 20.0) * 85.0
			_phase_tool = fmod(_phase_tool + tool_freq * dt, 1.0)
			var wave_shape := signf(sin(_phase_tool * TAU)) * 0.4 + sin(_phase_tool * TAU) * 0.6
			sample += wave_shape * 0.1 + raw_white * 0.05

		# 5. БИО-СИГНАТУРА ПАРАЗИТА
		if nearest_parasite_dist < 45.0:
			var proximity := 1.0 - (nearest_parasite_dist / 45.0)
			var pulse_rate := 1.2 + proximity * 4.5
			var beat := pow(maxf(0.0, sin(_bio_pulse_timer * TAU * pulse_rate)), 4.0)
			var bio_freq := 95.0 + proximity * 65.0
			_phase_bio = fmod(_phase_bio + bio_freq * dt, 1.0)
			sample += sin(_phase_bio * TAU) * beat * (0.22 * proximity)

		# 6. ИМПУЛЬСНЫЕ СОБЫТИЯ (Свисты Галилео, щелчки, удары)
		for c_idx in range(_chirps.size() - 1, -1, -1):
			var c: Dictionary = _chirps[c_idx]
			c["t"] += dt
			var progress: float = c["t"] / c["dur"]
			if progress >= 1.0:
				_chirps.remove_at(c_idx)
				continue

			var cur_freq: float = lerpf(c["f0"], c["f1"], progress)
			c["phase"] = fmod(c["phase"] + cur_freq * dt, 1.0)
			var attack: float = minf(progress / 0.1, 1.0)
			var release: float = 1.0 - progress
			var env: float = attack * release
			var phase_val: float = c["phase"]
			var noise_val: float = c["noise"]
			var vol_val: float = c["vol"]
			var wave: float = sin(phase_val * TAU) * (1.0 - noise_val) + raw_white * noise_val
			sample += wave * env * vol_val

		sample = clampf(sample, -0.85, 0.85)
		_playback.push_frame(Vector2(sample, sample))

func notify_grav_pull() -> void:
	_grav_hold_timer = 0.12
