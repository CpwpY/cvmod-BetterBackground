extends Node
## BetterBackground — 背景与装扮（0.70+）
##
## 功能：
##   1) 上传图片替换比赛环境背景（本地显示；可选压暗，避免背景太亮影响看球）；
##   2) 一键屏蔽场上其他玩家的游戏内装扮（Accessory；只隐藏别人，不隐藏自己）。
## 入口：设置 → 显示 → 背景与装扮。
## 纯本地显示：不改游戏本体/网络协议/他人客户端；图片复制到 user://BetterBackground/。

const MOD_TAG := "[BetterBackground]"
const CONFIG_PATH := "user://BetterBackground.json"
const BG_DIR := "user://BetterBackground"
const BG_PREFIX := "background"
const SETTINGS_PAGE := "显示"
const SETTINGS_BTN_NAME := "BetterBackground_Button"
const BG_LAYER_Z := -10
const UI_LAYER_Z := 100

var _booted := false
var _background_file := ""
var _dim := 0.30
var _hide_others := false
var _bb_hidden_nodes: Dictionary = {}
var _bg_texture: Texture2D = null

var _bg_layer: CanvasLayer
var _bg_root: Control
var _bg_tex: TextureRect
var _bg_dim: ColorRect

var _settings_btn: Button
var _ui_layer: CanvasLayer
var _ui_open := false
var _preview: TextureRect
var _dim_slider: HSlider
var _dim_label: Label
var _hide_check: CheckBox
var _status_label: Label
var _file_dialog: FileDialog
var _drop_connected := false


func apply(_mod_root: String) -> void:
	_booted = true
	process_priority = 1000
	set_process(true)
	_load_config()
	_ensure_settings_button()
	_apply_hide_others(_hide_others)
	# 背景层在 _process 里延迟创建，避免 mod 初始化时 add_child 父节点忙碌


func reset() -> void:
	_booted = false
	set_process(false)
	_restore_accessories()
	_dispose_ui()
	_remove_background_layer()
	if is_instance_valid(_settings_btn):
		var parent = _settings_btn.get_parent()
		if parent != null:
			parent.remove_child(_settings_btn)
		_settings_btn.queue_free()
	_settings_btn = null
	_hide_others = false


func uninstall(_mod_root: String) -> void:
	reset()
	if FileAccess.file_exists(CONFIG_PATH):
		DirAccess.remove_absolute(CONFIG_PATH)
	if not _background_file.is_empty() and _background_file.begins_with(BG_DIR):
		var abs := ProjectSettings.globalize_path(_background_file)
		if FileAccess.file_exists(abs):
			DirAccess.remove_absolute(abs)
	_background_file = ""
	_bg_texture = null


func _process(_delta: float) -> void:
	if not _booted:
		return
	if not is_instance_valid(_settings_btn):
		_ensure_settings_button()
	if _hide_others:
		_apply_hide_others(true)
	# 若配置里有背景但层还没建（例如启动瞬间），补建并套用
	if not _background_file.is_empty() and not is_instance_valid(_bg_layer):
		_apply_background()


# ============================ 配置 ============================

func _load_config() -> void:
	_background_file = ""
	_dim = 0.30
	_hide_others = false
	_bg_texture = null
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return
	var raw := f.get_as_text()
	f.close()
	var data = JSON.parse_string(raw)
	if not (data is Dictionary):
		return
	_background_file = str(data.get("background_file", ""))
	_dim = clampf(float(data.get("dim", 0.30)), 0.0, 0.85)
	_hide_others = bool(data.get("hide_others", false))
	if not _background_file.is_empty():
		_bg_texture = _load_texture(_background_file)
		if _bg_texture == null:
			_background_file = ""


func _save_config() -> void:
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"background_file": _background_file,
		"dim": _dim,
		"hide_others": _hide_others,
	}, "\t"))
	f.close()


# ============================ 背景层 ============================

func _ensure_background_layer() -> bool:
	if is_instance_valid(_bg_layer) and is_instance_valid(_bg_root):
		return true
	if not is_inside_tree():
		return false
	_bg_layer = CanvasLayer.new()
	_bg_layer.name = "BetterBackground_Layer"
	_bg_layer.layer = BG_LAYER_Z
	_bg_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(_bg_layer)
	_bg_root = Control.new()
	_bg_root.name = "Root"
	_bg_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_layer.add_child(_bg_root)
	_bg_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_tex = TextureRect.new()
	_bg_tex.name = "BackgroundImage"
	_bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bg_root.add_child(_bg_tex)
	_bg_tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_dim = ColorRect.new()
	_bg_dim.name = "Dim"
	_bg_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_dim.color = Color(0.0, 0.0, 0.0, _dim)
	_bg_root.add_child(_bg_dim)
	_bg_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_root.visible = false
	return true


func _remove_background_layer() -> void:
	if is_instance_valid(_bg_layer):
		_bg_layer.queue_free()
	_bg_layer = null
	_bg_root = null
	_bg_tex = null
	_bg_dim = null


func _apply_background() -> void:
	if not _ensure_background_layer():
		return
	if _bg_texture == null:
		_bg_root.visible = false
		_bg_tex.texture = null
	else:
		_bg_tex.texture = _bg_texture
		_bg_dim.color = Color(0.0, 0.0, 0.0, _dim)
		_bg_root.visible = true
	_update_preview()


func _set_background_from_external(path: String) -> bool:
	var img := _load_image_file(path)
	if img == null:
		_set_status("图片读取失败：只支持 PNG / JPG / WEBP")
		return false
	var ext := path.get_extension().to_lower()
	if ext == "jpeg":
		ext = "jpg"
	if ext not in ["png", "jpg", "webp"]:
		ext = "png"
	DirAccess.make_dir_recursive_absolute(BG_DIR)
	var rel := "%s/%s.%s" % [BG_DIR, BG_PREFIX, ext]
	var abs := ProjectSettings.globalize_path(rel)
	if not _copy_file(path, abs):
		_set_status("复制图片失败")
		return false
	# 清掉旧的其它扩展名副本
	for e in ["png", "jpg", "webp"]:
		if e == ext:
			continue
		var old_abs := ProjectSettings.globalize_path("%s/%s.%s" % [BG_DIR, BG_PREFIX, e])
		if FileAccess.file_exists(old_abs):
			DirAccess.remove_absolute(old_abs)
	_background_file = rel
	_bg_texture = ImageTexture.create_from_image(img)
	_save_config()
	_apply_background()
	_set_status("已设置背景：" + path.get_file())
	return true


func _clear_background() -> void:
	for e in ["png", "jpg", "webp"]:
		var abs := ProjectSettings.globalize_path("%s/%s.%s" % [BG_DIR, BG_PREFIX, e])
		if FileAccess.file_exists(abs):
			DirAccess.remove_absolute(abs)
	_background_file = ""
	_bg_texture = null
	_save_config()
	_apply_background()
	_set_status("已清除背景，恢复默认")


func _set_dim(v: float) -> void:
	_dim = clampf(v, 0.0, 0.85)
	if is_instance_valid(_bg_dim):
		_bg_dim.color = Color(0.0, 0.0, 0.0, _dim)
	if is_instance_valid(_dim_label):
		_dim_label.text = "背景压暗：%d%%" % int(round(_dim * 100.0))
	_save_config()


func _copy_file(src_abs: String, dst_abs: String) -> bool:
	var sf := FileAccess.open(src_abs, FileAccess.READ)
	if sf == null:
		return false
	var bytes := sf.get_buffer(sf.get_length())
	sf.close()
	var df := FileAccess.open(dst_abs, FileAccess.WRITE)
	if df == null:
		return false
	df.store_buffer(bytes)
	df.close()
	return true


func _load_image_file(path: String) -> Image:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var bytes := f.get_buffer(f.get_length())
	f.close()
	if bytes.is_empty():
		return null
	var ext := path.get_extension().to_lower()
	var img := Image.new()
	var err := ERR_UNAVAILABLE
	if ext == "png":
		err = img.load_png_from_buffer(bytes)
	elif ext in ["jpg", "jpeg"]:
		err = img.load_jpg_from_buffer(bytes)
	elif ext == "webp":
		err = img.load_webp_from_buffer(bytes)
	else:
		err = img.load_png_from_buffer(bytes)
		if err != OK:
			err = img.load_jpg_from_buffer(bytes)
	if err != OK or img.is_empty():
		return null
	return img


func _load_texture(path: String) -> Texture2D:
	var img := _load_image_file(path)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)


# ============================ 屏蔽其他玩家装扮 ============================

func _apply_hide_others(enabled: bool) -> void:
	if not enabled:
		_restore_bb_hidden_nodes()
		return
	if not is_instance_valid(Game):
		return
	var players = Game.get("players")
	if not (players is Array):
		return
	var self_player = Game.get("cur_player")
	var active_ids: Dictionary = {}
	for p in players:
		if p == null or not is_instance_valid(p):
			continue
		var an = p.get("accessory_node")
		if an == null or not is_instance_valid(an):
			continue
		if not (an is CanvasItem):
			continue
		var nid: int = an.get_instance_id()
		if p == self_player:
			# 自己只撤销 BB 曾经隐藏过的节点；尊重皮肤等其它 mod 对自身装扮的显隐决定。
			if _bb_hidden_nodes.has(nid):
				(an as CanvasItem).visible = true
				_bb_hidden_nodes.erase(nid)
			continue
		active_ids[nid] = true
		if (an as CanvasItem).visible:
			(an as CanvasItem).visible = false
			_bb_hidden_nodes[nid] = an
	# 换人/离场后，BB 之前隐藏但现已不是“其他玩家”的节点恢复显示；其它 mod 原本隐藏的节点不归 BB 管。
	for nid in _bb_hidden_nodes.keys():
		if active_ids.has(nid):
			continue
		var hidden = _bb_hidden_nodes[nid]
		if is_instance_valid(hidden) and hidden is CanvasItem:
			(hidden as CanvasItem).visible = true
		_bb_hidden_nodes.erase(nid)


func _restore_bb_hidden_nodes() -> void:
	for nid in _bb_hidden_nodes.keys():
		var an = _bb_hidden_nodes[nid]
		if is_instance_valid(an) and an is CanvasItem:
			(an as CanvasItem).visible = true
	_bb_hidden_nodes.clear()


func _restore_accessories() -> void:
	_apply_hide_others(false)


func _set_hide_others(on: bool) -> void:
	_hide_others = on
	_save_config()
	_apply_hide_others(on)
	_set_status("其他玩家装扮：" + ("已屏蔽" if on else "显示"))


# ============================ 设置入口 / 面板 ============================

func _ensure_settings_button() -> void:
	if is_instance_valid(_settings_btn):
		return
	if not is_instance_valid(GameCanvs):
		return
	var st = GameCanvs.get("setting")
	if st == null or not is_instance_valid(st):
		return
	var pages = st.get("setting_dic")
	if not (pages is Dictionary) or not pages.has(SETTINGS_PAGE):
		return
	var page = pages[SETTINGS_PAGE]
	if page == null or not is_instance_valid(page):
		return
	var b := Button.new()
	b.name = SETTINGS_BTN_NAME
	b.text = "背景与装扮"
	b.custom_minimum_size = Vector2(0, 50)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(_open_ui)
	page.add_child(b)
	_settings_btn = b


func _ensure_ui() -> void:
	if is_instance_valid(_ui_layer):
		return
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "BetterBackground_EditorLayer"
	_ui_layer.layer = UI_LAYER_Z
	get_tree().root.add_child(_ui_layer)
	var root := Control.new()
	root.name = "Root"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(780, 600)
	center.add_child(panel)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.11, 0.14, 0.98)
	style.border_color = Color(1, 1, 1, 0.16)
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	panel.add_theme_stylebox_override("panel", style)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)
	var title := Label.new()
	title.text = "背景与装扮（BetterBackground）"
	title.add_theme_font_size_override("font_size", 26)
	vbox.add_child(title)
	var hint := Label.new()
	hint.text = "背景只改本机显示；屏蔽装扮只隐藏其他玩家的游戏内装扮（Accessory），不隐藏自己"
	hint.add_theme_font_size_override("font_size", 15)
	hint.modulate = Color(1, 1, 1, 0.65)
	vbox.add_child(hint)
	var preview_box := PanelContainer.new()
	preview_box.custom_minimum_size = Vector2(0, 280)
	preview_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(preview_box)
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0, 0, 0, 0.85)
	pstyle.set_corner_radius_all(8)
	preview_box.add_theme_stylebox_override("panel", pstyle)
	_preview = TextureRect.new()
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview_box.add_child(_preview)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	vbox.add_child(row)
	var pick_btn := Button.new()
	pick_btn.text = "上传背景图片（打开系统图库/图片文件夹）"
	pick_btn.custom_minimum_size = Vector2(330, 44)
	pick_btn.focus_mode = Control.FOCUS_NONE
	pick_btn.add_theme_font_size_override("font_size", 18)
	pick_btn.pressed.connect(_open_file_dialog)
	row.add_child(pick_btn)
	var clear_btn := Button.new()
	clear_btn.text = "清除背景"
	clear_btn.custom_minimum_size = Vector2(110, 44)
	clear_btn.focus_mode = Control.FOCUS_NONE
	clear_btn.add_theme_font_size_override("font_size", 18)
	clear_btn.pressed.connect(_clear_background)
	row.add_child(clear_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var close_btn := Button.new()
	close_btn.text = "关闭"
	close_btn.custom_minimum_size = Vector2(100, 44)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.add_theme_font_size_override("font_size", 18)
	close_btn.pressed.connect(_close_ui)
	row.add_child(close_btn)
	var pick_hint := Label.new()
	pick_hint.text = "支持 JPG/PNG/WEBP；也可以把图片从资源管理器/相册直接拖进游戏窗口当背景。上传后复制到本地并立即生效。"
	pick_hint.add_theme_font_size_override("font_size", 13)
	pick_hint.modulate = Color(1, 1, 1, 0.6)
	pick_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(pick_hint)
	var dim_row := HBoxContainer.new()
	dim_row.add_theme_constant_override("separation", 10)
	vbox.add_child(dim_row)
	_dim_label = Label.new()
	_dim_label.text = "背景压暗：%d%%" % int(round(_dim * 100.0))
	_dim_label.add_theme_font_size_override("font_size", 17)
	_dim_label.custom_minimum_size = Vector2(150, 0)
	dim_row.add_child(_dim_label)
	_dim_slider = HSlider.new()
	_dim_slider.min_value = 0.0
	_dim_slider.max_value = 0.85
	_dim_slider.step = 0.01
	_dim_slider.value = _dim
	_dim_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dim_slider.focus_mode = Control.FOCUS_NONE
	_dim_slider.value_changed.connect(_set_dim)
	dim_row.add_child(_dim_slider)
	_hide_check = CheckBox.new()
	_hide_check.text = "屏蔽其他玩家装扮（一键）"
	_hide_check.focus_mode = Control.FOCUS_NONE
	_hide_check.add_theme_font_size_override("font_size", 18)
	_hide_check.tooltip_text = "勾上后隐藏场上除你以外所有玩家的游戏内装扮（Accessory）；不影响自己，也不影响别人客户端。"
	_hide_check.button_pressed = _hide_others
	_hide_check.toggled.connect(_set_hide_others)
	vbox.add_child(_hide_check)
	_status_label = Label.new()
	_status_label.text = "背景：" + ("已设置" if _bg_texture != null else "未设置（默认黑色）")
	_status_label.add_theme_font_size_override("font_size", 15)
	_status_label.modulate = Color(0.8, 0.95, 1.0, 0.9)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_label)
	_ui_layer.visible = false


func _open_ui() -> void:
	_ensure_ui()
	if not is_instance_valid(_ui_layer):
		return
	_update_preview()
	if is_instance_valid(_dim_slider):
		_dim_slider.set_value_no_signal(_dim)
	if is_instance_valid(_dim_label):
		_dim_label.text = "背景压暗：%d%%" % int(round(_dim * 100.0))
	if is_instance_valid(_hide_check):
		_hide_check.set_pressed_no_signal(_hide_others)
	_ui_layer.visible = true
	_ui_open = true
	_connect_window_drop()


func _close_ui() -> void:
	_disconnect_window_drop()
	_close_file_dialog()
	if is_instance_valid(_ui_layer):
		_ui_layer.visible = false
	_ui_open = false


func _dispose_ui() -> void:
	_close_ui()
	if is_instance_valid(_ui_layer):
		_ui_layer.queue_free()
	_ui_layer = null
	_preview = null
	_dim_slider = null
	_dim_label = null
	_hide_check = null
	_status_label = null
	if is_instance_valid(_file_dialog):
		_file_dialog.queue_free()
	_file_dialog = null


func _update_preview() -> void:
	if not is_instance_valid(_preview):
		return
	_preview.texture = _bg_texture


func _set_status(text: String) -> void:
	if is_instance_valid(_status_label):
		_status_label.text = text


# ============================ 文件选择（与 BetterModMaker 一致） ============================

func _connect_window_drop() -> void:
	if _drop_connected:
		return
	var w := get_window()
	if w != null and not w.files_dropped.is_connected(_on_files_dropped):
		w.files_dropped.connect(_on_files_dropped)
		_drop_connected = true


func _disconnect_window_drop() -> void:
	if not _drop_connected:
		return
	var w := get_window()
	if w != null and w.files_dropped.is_connected(_on_files_dropped):
		w.files_dropped.disconnect(_on_files_dropped)
	_drop_connected = false


func _on_files_dropped(files: PackedStringArray) -> void:
	if not _ui_open or not is_instance_valid(_ui_layer) or not _ui_layer.visible:
		return
	for f in files:
		var ext := str(f).get_extension().to_lower()
		if ext in ["png", "jpg", "jpeg", "webp"]:
			if _set_background_from_external(str(f)):
				_set_status("已从拖入的图片设置背景：" + str(f).get_file())
			return
	_set_status("拖入的不是图片：请从资源管理器/相册拖 JPG/PNG/WEBP 图片进来")


func _open_file_dialog() -> void:
	if not is_instance_valid(_file_dialog):
		_file_dialog = FileDialog.new()
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.file_selected.connect(_on_file_selected)
		get_tree().root.add_child(_file_dialog)
	# 和 BetterModMaker 一样：优先用系统原生文件选择器，默认打开 Windows「图片/相册」文件夹；
	# headless 测试时退回 Godot 内置对话框。
	_file_dialog.use_native_dialog = DisplayServer.get_name() != "headless"
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.title = "选择背景图片（系统图库 / 图片文件夹，PNG/JPG/WEBP）"
	_file_dialog.filters = PackedStringArray([
		"*.png, *.jpg, *.jpeg, *.webp ; 图片文件（PNG/JPG/WEBP）",
		"*.jpg, *.jpeg ; JPG 图片",
		"*.png ; PNG 图片",
		"*.* ; 所有文件",
	])
	var pics := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if pics.is_empty() or not DirAccess.dir_exists_absolute(pics):
		pics = "D:/"
	_file_dialog.current_dir = pics
	_file_dialog.popup_centered_ratio(0.72)


func _close_file_dialog() -> void:
	if is_instance_valid(_file_dialog):
		_file_dialog.hide()


func _on_file_selected(path: String) -> void:
	_set_background_from_external(path)
