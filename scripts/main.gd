extends Control
## 星际2素材查看器 — 主界面与运行时逻辑。
##
## 数据由 helper（Node + CascLib）按需从本地星际2客户端抽取：
## GameData -> catalog.json，单位 -> m3/m3a/dds/ogg -> glb/png/ogg 缓存。

const RACE_ORDER := ["terran", "zerg", "protoss", "neutral"]
const RACE_LABEL := {"terran": "人族", "zerg": "虫族", "protoss": "神族", "neutral": "中立"}
const RACE_COLOR := {
	"terran": Color("#3f7fbd"), "zerg": Color("#7b4b9d"),
	"protoss": Color("#c9a227"), "neutral": Color("#5c6b7a"),
}

const CATEGORY_LABEL := {"unit": "单位", "building": "建筑"}
const ATTRIBUTE_LABEL := {
	"Light": "轻型", "Armored": "重甲", "Biological": "生物", "Mechanical": "机械",
	"Structure": "建筑", "Massive": "巨型", "Psionic": "灵能", "Heroic": "英雄",
	"Summoned": "召唤物", "Burrowed": "潜地", "Cloaked": "隐形", "Detector": "侦测",
	"Untargetable": "无法选中", "NoScore": "无分数", "Invulnerable": "无敌",
}
const PLANE_LABEL := {"Ground": "地面", "Air": "空中"}

const TEAM_COLORS := [
	[255, 3, 3], [0, 66, 255], [28, 230, 185], [84, 0, 129],
	[255, 252, 1], [254, 138, 14], [32, 192, 0], [229, 91, 176],
	[149, 150, 151], [126, 191, 241], [16, 98, 70], [78, 42, 4],
	[40, 40, 40], [0, 0, 0],
]

## 目录数据结构版本（catalog.json 的 schema 字段）：低于此版本时自动重新扫描 GameData。
## v2: 新增单位死亡动画模型（deaths）；过滤转场/剧情背景板占位头像。
const CATALOG_SCHEMA := 2
const ANIM_PATTERNS := {
	"待机": ["stand", "idle"],
	"移动": ["walk", "run", "move"],
	"攻击": ["attack"],
	"施法": ["spell", "cast"],
	"死亡": ["death", "die"],
	"胜利": ["victory", "win"],
	"舞蹈": ["dance"],
}

## 抽取缓存格式版本：helper 的 glb 输出有变化时递增，让旧缓存自动失效。
## v2: 逆绑定矩阵改用 M3 自带的 absoluteInverseBoneRestPositions。
## v3: 法线贴图覆盖文件从 DXT5nm 打包格式还原为标准 RGB 法线。
## v4: result.json 增加按材质的队伍色开关与 UV 滚动（坦克履带）信息。
## v5: 无基础贴图覆盖的模型在 textures/ 中额外写入 glb 内嵌贴图。
## v6: materials 增加 M3 混合模式（特效材质改用加色/半透明着色器）。
## v7: 新版 M3（MAT_ v20 / LAYR v26）的材质信息兜底解析，恢复蒙斯克等单位的队伍色。
## v8: 材质名与护盾外壳隐藏标记（Mat_Immortal_Shield 六边形护盾层不再常驻显示）。
## v9: 新版 M3 的蒙皮逆绑定矩阵修补（修复 HHHellion 肖像等姿势错乱）。
## v10: 被跳过 LAYR 表的材质用字节级解析补全漫反射贴图与队伍色遮罩。
## v11: 视频贴图材质（蒙斯克合作单位的雪花背景）标记隐藏，不再盖住头像。
## v12: 肖像相机支持挂在父骨骼下的 CameraPortrait（被感染的女妖等）；蒙斯克虫族奴仆头像隐藏视频叠层。
const CACHE_VERSION := 12

var _catalog: Dictionary = {}
var _profile_id := "melee"
var _units: Array = []
var _filtered: Array = []
var _current_unit: Dictionary = {}
var _current_key := ""
var _unit_icon_cache: Dictionary = {}
var _texture_cache: Dictionary = {}

var _app_dir := ""
var _data_dir := ""
var _cache_dir := ""
var _helper_dir := ""
var _helper_node := ""
var _helper_js := ""
var _storage_path := ""
var _storage_build := 0
var _catalog_build := 0

var _settings := ConfigFile.new()
var _settings_dialog: AcceptDialog
var _client_edit: LineEdit

# UI
var _top_bar: PanelContainer
var _mode_buttons: Dictionary = {}
var _search_edit: LineEdit
var _race_filter: OptionButton
var _category_filter: OptionButton
var _commander_filter: OptionButton
var _commander_row: HBoxContainer
var _grid_toggle: Button
var _unit_tree: Tree
var _unit_grid: ItemList
var _count_label: Label
var _left_stack: Control

var _detail_box: VBoxContainer
var _detail_scroll: ScrollContainer
var _detail_icon: TextureRect
var _detail_name: Label
var _detail_sub: Label
var _portrait_panel: PanelContainer
var _portrait_viewport: SubViewport
var _portrait_stage: Node3D
var _portrait_model_root: Node3D
var _portrait_camera: Camera3D
var _portrait_player: AnimationPlayer
var _portrait_label: Label
var _portrait_team_materials: Array = []
var _portrait_pid := -1
var _portrait_key := ""
var _portrait_dir := ""
var _portrait_loaded_key := ""
var _portrait_durs: Dictionary = {}
var _portrait_pending: Array = []
var _card_pages: Array = []
var _card_page_id := ""
var _card_grid: GridContainer
var _card_page_label: Label
var _card_back: Button
var _card_head: HBoxContainer
var _card_host: VBoxContainer

var _viewport_container: SubViewportContainer
var _viewport: SubViewport
var _world: Node3D
var _camera: Camera3D
var _model_root: Node3D
var _ground: MeshInstance3D
var _air_shadow: MeshInstance3D
var _anim_player: AnimationPlayer
var _anim_select: OptionButton
var _anim_bar: HBoxContainer
var _anim_play_btn: Button
var _anim_loop: Button
var _anim_speed: HSlider
var _anim_speed_label: Label
var _anim_controls: VBoxContainer
var _model_status: Label
var _model_overlay: Control
var _model_overlay_label: Label

var _team_swatch_box: HBoxContainer
var _team_buttons: Array = []
var _team_toggle: Button
var _team_color_index := 1
var _team_enabled := true
var _team_materials: Array = []
var _scroll_mats: Array = []
var _uv_scroll: Dictionary = {}
var _anim_playing_name := ""
var _cmd_playlist: Array[String] = []
var _cmd_playlist_index := 0
var _cmd_anim_label := ""

var _sound_event_buttons: Dictionary = {}
var _sound_flow: HFlowContainer
var _sound_title: Label
var _sound_events: Array = []
var _sound_event_index := 0
var _audio_player: AudioStreamPlayer
var _sound_queue: Array = []

var _status_label: Label
var _build_label: Label
var _client_label: Label
var _settings_button: Button

var _yaw := deg_to_rad(208.0)
var _pitch := deg_to_rad(-12.0)
var _distance := 4.0
var _target := Vector3.ZERO
var _dragging := false
var _panning := false
var _last_mouse := Vector2.ZERO

var _extract_queue: Array = []
var _extract_pid := -1
var _extract_key := ""
var _extract_unit: Dictionary = {}
var _extract_dir := ""
var _extract_started := 0.0
var _preview_mode := false
var _preview_anim := ""
var _preview_name := ""
var _preview_return_btn: Button
var _loaded_model_data: Dictionary = {}

var _scan_pid := -1
var _scan_progress_file := ""
var _scan_stage := ""
var _debug_export_dir := ""
var _debug_play_sound := false
var _debug_card_page := ""
var _debug_commander := ""
var _debug_transform := false
var _debug_related := false
var _debug_anim := ""
var _debug_anim_time := -1.0
var _debug_no_normal := false
var _debug_no_emissive := false
var _debug_no_team := false
var _debug_card := ""
var _debug_related_index := 0
var _debug_death := -1
var _debug_detail_scroll := -1
var _debug_portrait_yaw := 0.0
var _debug_portrait_zoom := 1.0
var _no_mesh_model := false

var _theme_accent := Color("#4fd1ff")
var _theme_bg := Color("#080c12")
var _theme_panel := Color("#101722")
var _theme_panel2 := Color("#0c121b")
var _theme_border := Color("#22303f")
var _theme_text := Color("#d9e4f0")
var _theme_muted := Color("#8ea0b5")
var _theme_danger := Color("#ff6b6b")


func _ready() -> void:
	_app_dir = _resolve_app_dir()
	_data_dir = _app_dir.path_join("data")
	_cache_dir = _app_dir.path_join("cache")
	_helper_dir = _helper_dir_path()
	_helper_node = _helper_dir.path_join("node.exe")
	_helper_js = _helper_dir.path_join("helper.js")
	_settings.load("user://settings.cfg")

	_load_catalog()
	_setup_theme()
	_setup_ui()
	_setup_3d()
	_team_color_index = int(_settings.get_value("ui", "team_color", 1))
	_team_enabled = bool(_settings.get_value("ui", "team_enabled", true))
	_team_toggle.set_pressed_no_signal(_team_enabled)
	_team_toggle.text = "开" if _team_enabled else "关"
	_update_team_swatch_selection()

	_storage_path = _detect_storage_path()
	_storage_build = _read_client_build()
	_catalog_build = int(_catalog.get("build", 0))
	_update_status()

	if _storage_path == "":
		_show_model_overlay("未找到星际2客户端\n请在“设置”里选择客户端目录")
	elif _catalog_build == 0:
		# 首次运行（或 data 目录被删）：自动扫描客户端生成目录与图标
		_start_catalog_rebuild()
	elif int(_catalog.get("schema", 1)) < CATALOG_SCHEMA:
		_start_catalog_rebuild()
	elif _storage_build > 0 and _catalog_build != _storage_build:
		_start_catalog_rebuild()

	var want_profile := str(_settings.get_value("ui", "profile", "melee"))
	if not _catalog.get("profiles", {}).has(want_profile):
		want_profile = "melee"
	_set_profile(want_profile)

	var last_key := str(_settings.get_value("ui", "last_unit", ""))
	_apply_saved_window()

	# Debug/testing hooks: -- --profile melee --unit Marine --shot out.png
	var shot_path := ""
	var uargs := OS.get_cmdline_user_args()
	for i in uargs.size():
		if uargs[i] == "--profile" and i + 1 < uargs.size():
			_set_profile(uargs[i + 1])
		elif uargs[i] == "--unit" and i + 1 < uargs.size():
			last_key = uargs[i + 1]
		elif uargs[i] == "--shot" and i + 1 < uargs.size():
			shot_path = uargs[i + 1]
		elif uargs[i] == "--grid":
			_grid_toggle.button_pressed = true
			_on_grid_toggled(true)
		elif uargs[i] == "--export" and i + 1 < uargs.size():
			_debug_export_dir = uargs[i + 1]
		elif uargs[i] == "--play":
			_debug_play_sound = true
		elif uargs[i] == "--settings":
			call_deferred("_open_settings")
		elif uargs[i] == "--card-page" and i + 1 < uargs.size():
			_debug_card_page = uargs[i + 1]
		elif uargs[i] == "--commander" and i + 1 < uargs.size():
			_debug_commander = uargs[i + 1]
		elif uargs[i] == "--transform":
			_debug_transform = true
		elif uargs[i] == "--related":
			_debug_related = true
		elif uargs[i] == "--anim" and i + 1 < uargs.size():
			_debug_anim = uargs[i + 1]
		elif uargs[i] == "--anim-time" and i + 1 < uargs.size():
			_debug_anim_time = float(uargs[i + 1])
		elif uargs[i] == "--no-normal":
			_debug_no_normal = true
		elif uargs[i] == "--no-emissive":
			_debug_no_emissive = true
		elif uargs[i] == "--no-team":
			_debug_no_team = true
		elif uargs[i] == "--card" and i + 1 < uargs.size():
			_debug_card = uargs[i + 1]
		elif uargs[i] == "--related-index" and i + 1 < uargs.size():
			_debug_related_index = int(uargs[i + 1])
		elif uargs[i] == "--death" and i + 1 < uargs.size():
			_debug_death = int(uargs[i + 1])
		elif uargs[i] == "--detail-scroll" and i + 1 < uargs.size():
			_debug_detail_scroll = int(uargs[i + 1])
		elif uargs[i] == "--portrait-yaw" and i + 1 < uargs.size():
			_debug_portrait_yaw = float(uargs[i + 1])
		elif uargs[i] == "--portrait-zoom" and i + 1 < uargs.size():
			_debug_portrait_zoom = float(uargs[i + 1])
	if _debug_commander != "":
		for i in _commander_filter.item_count:
			if _commander_filter.get_item_text(i) == _debug_commander:
				_commander_filter.select(i)
				_rebuild_list()
				break
	if last_key != "":
		_select_by_key(last_key)
	else:
		var default_unit := "Marine" if _profile_id == "melee" else ""
		if default_unit != "" and _has_unit(default_unit):
			_select_by_key(default_unit)
		elif _filtered.size() > 0:
			_select_unit(_filtered[0])
	if _debug_card_page != "":
		_show_card_page(_debug_card_page)
	if _debug_transform:
		_debug_do_transform()
	if _debug_related:
		_debug_do_related()
	if _debug_death >= 0:
		var dlist: Array = _current_unit.get("deaths", []) if _current_unit.get("deaths", null) is Array else []
		if _debug_death < dlist.size() and dlist[_debug_death] is Dictionary:
			var dm: Dictionary = dlist[_debug_death]
			_preview_related_model(dm, str(dm.get("previewAnim", "Death")))
	if shot_path != "":
		_debug_capture(shot_path)


func _resolve_app_dir() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir()
	return ProjectSettings.globalize_path("res://")


func _helper_dir_path() -> String:
	var candidates := [
		_app_dir.path_join("helper"),
		ProjectSettings.globalize_path("res://helper"),
	]
	for p in candidates:
		if FileAccess.file_exists(p.path_join("helper.js")):
			return p
	return candidates[0]


# ---------------------------------------------------------------- theme / UI

func _setup_theme() -> void:
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"Microsoft YaHei UI", "Microsoft YaHei", "SimHei",
		"Noto Sans CJK SC", "Noto Sans SC", "sans-serif",
	])
	var th := Theme.new()
	th.default_font = font
	th.default_font_size = 15
	th.set_color("font_color", "Label", _theme_text)
	th.set_color("font_color", "Button", _theme_text)
	th.set_color("font_hover_color", "Button", Color.WHITE)
	th.set_color("font_pressed_color", "Button", Color.WHITE)
	th.set_color("font_color", "CheckButton", _theme_text)
	th.set_color("font_color", "OptionButton", _theme_text)
	th.set_color("font_color", "LineEdit", _theme_text)
	th.set_color("font_placeholder_color", "LineEdit", _theme_muted)

	var panel := _flat(_theme_panel, _theme_border, 1, 8)
	th.set_stylebox("panel", "PanelContainer", panel)
	var panel2 := _flat(_theme_panel2, _theme_border, 1, 6)
	th.set_stylebox("panel", "Panel", panel2)

	th.set_stylebox("normal", "Button", _flat(Color("#16202d"), _theme_border, 1, 6))
	th.set_stylebox("hover", "Button", _flat(Color("#1d2b3c"), _theme_accent.darkened(0.3), 1, 6))
	th.set_stylebox("pressed", "Button", _flat(Color("#233a50"), _theme_accent, 1, 6))
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_stylebox("disabled", "Button", _flat(Color("#121a24"), _theme_border.darkened(0.3), 1, 6))

	th.set_stylebox("normal", "OptionButton", _flat(Color("#16202d"), _theme_border, 1, 6))
	th.set_stylebox("hover", "OptionButton", _flat(Color("#1d2b3c"), _theme_accent.darkened(0.3), 1, 6))
	th.set_stylebox("pressed", "OptionButton", _flat(Color("#233a50"), _theme_accent, 1, 6))
	th.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())

	th.set_stylebox("normal", "LineEdit", _flat(Color("#0b1119"), _theme_border, 1, 6))
	th.set_stylebox("focus", "LineEdit", _flat(Color("#0b1119"), _theme_accent, 1, 6))

	var tree_panel := _flat(Color("#0b1119"), _theme_border, 1, 6)
	th.set_stylebox("panel", "Tree", tree_panel)
	th.set_color("font_color", "Tree", _theme_text)
	th.set_color("font_selected_color", "Tree", Color.WHITE)
	th.set_stylebox("selected", "Tree", _flat(Color("#1d3750"), _theme_accent.darkened(0.2), 1, 4))
	th.set_stylebox("selected_focus", "Tree", _flat(Color("#1d3750"), _theme_accent, 1, 4))

	th.set_stylebox("normal", "ItemList", _flat(Color("#0b1119"), _theme_border, 1, 6))
	th.set_stylebox("focus", "ItemList", _flat(Color("#0b1119"), _theme_accent, 1, 6))
	th.set_color("font_color", "ItemList", _theme_text)

	th.set_stylebox("normal", "CheckButton", _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0))
	th.set_stylebox("hover", "CheckButton", _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0))
	th.set_stylebox("pressed", "CheckButton", _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0))

	theme = th


func _flat(bg: Color, border: Color, width: int = 1, radius: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb


func _setup_ui() -> void:
	var bg := ColorRect.new()
	bg.color = _theme_bg
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 6)
	add_child(root)
	root.set_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)

	_build_top_bar(root)

	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 6)
	root.add_child(main)

	_build_left_panel(main)
	_build_center(main)
	_build_right_panel(main)

	_build_audio_bar(root)
	_build_status_bar(root)

	_build_model_overlay()
	_build_settings_dialog()
	_build_loading_overlay()


func _build_top_bar(parent: Control) -> void:
	_top_bar = PanelContainer.new()
	parent.add_child(_top_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_top_bar.add_child(row)

	var title := Label.new()
	title.text = "星际2素材查看器"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", _theme_accent)
	row.add_child(title)

	var spacer0 := Control.new()
	spacer0.custom_minimum_size.x = 14
	row.add_child(spacer0)

	var group := ButtonGroup.new()
	for prof in [["melee", "对战"], ["wol", "自由之翼"], ["hots", "虫群之心"],
			["lotv", "虚空之遗"], ["nova", "诺娃"], ["coop", "合作"]]:
		var b := Button.new()
		b.text = prof[1]
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_on_mode_pressed.bind(prof[0]))
		row.add_child(b)
		_mode_buttons[prof[0]] = b

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_client_label = Label.new()
	_client_label.add_theme_color_override("font_color", _theme_muted)
	_client_label.add_theme_font_size_override("font_size", 12)
	_client_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_client_label.custom_minimum_size.x = 300
	row.add_child(_client_label)

	_settings_button = Button.new()
	_settings_button.text = "设置"
	_settings_button.focus_mode = Control.FOCUS_NONE
	_settings_button.pressed.connect(_open_settings)
	row.add_child(_settings_button)

	var refresh := Button.new()
	refresh.text = "刷新目录"
	refresh.focus_mode = Control.FOCUS_NONE
	refresh.pressed.connect(_start_catalog_rebuild)
	row.add_child(refresh)


func _build_left_panel(parent: Control) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 310
	parent.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "搜索单位 / 英文 ID…"
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(func(_t: String) -> void: _rebuild_list())
	box.add_child(_search_edit)

	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 4)
	box.add_child(filters)

	_race_filter = OptionButton.new()
	for item in [["全部种族", "all"], ["人族", "terran"], ["虫族", "zerg"],
			["神族", "protoss"], ["中立", "neutral"]]:
		_race_filter.add_item(item[0])
	_race_filter.item_selected.connect(func(_i: int) -> void: _rebuild_list())
	filters.add_child(_race_filter)

	_category_filter = OptionButton.new()
	for item in [["全部", "all"], ["单位", "unit"], ["建筑", "building"]]:
		_category_filter.add_item(item[0])
	_category_filter.item_selected.connect(func(_i: int) -> void: _rebuild_list())
	filters.add_child(_category_filter)

	_grid_toggle = Button.new()
	_grid_toggle.text = "网格"
	_grid_toggle.toggle_mode = true
	_grid_toggle.focus_mode = Control.FOCUS_NONE
	_grid_toggle.toggled.connect(_on_grid_toggled)
	filters.add_child(_grid_toggle)

	_commander_row = HBoxContainer.new()
	_commander_row.add_theme_constant_override("separation", 4)
	box.add_child(_commander_row)
	var cl := Label.new()
	cl.text = "指挥官"
	cl.add_theme_color_override("font_color", _theme_muted)
	_commander_row.add_child(cl)
	_commander_filter = OptionButton.new()
	_commander_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_commander_filter.item_selected.connect(func(_i: int) -> void: _rebuild_list())
	_commander_row.add_child(_commander_filter)
	_commander_row.visible = false

	_count_label = Label.new()
	_count_label.add_theme_color_override("font_color", _theme_muted)
	_count_label.add_theme_font_size_override("font_size", 12)
	box.add_child(_count_label)

	_left_stack = Control.new()
	_left_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_left_stack)

	_unit_tree = Tree.new()
	_unit_tree.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_unit_tree.columns = 2
	_unit_tree.column_titles_visible = false
	_unit_tree.hide_root = true
	_unit_tree.select_mode = Tree.SELECT_ROW
	_unit_tree.set_column_expand(0, true)
	_unit_tree.set_column_expand(1, false)
	_unit_tree.set_column_custom_minimum_width(1, 116)
	_unit_tree.item_selected.connect(_on_tree_selected)
	_left_stack.add_child(_unit_tree)

	_unit_grid = ItemList.new()
	_unit_grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_unit_grid.icon_mode = ItemList.ICON_MODE_TOP
	_unit_grid.fixed_icon_size = Vector2i(52, 52)
	_unit_grid.max_columns = 0
	_unit_grid.same_column_width = true
	_unit_grid.fixed_column_width = 92
	_unit_grid.visible = false
	_unit_grid.item_selected.connect(_on_grid_selected)
	_left_stack.add_child(_unit_grid)


func _build_center(parent: Control) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	_viewport_container = SubViewportContainer.new()
	_viewport_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport_container.stretch = true
	_viewport_container.focus_mode = Control.FOCUS_ALL
	_viewport_container.gui_input.connect(_on_viewport_input)
	var view_wrap := Control.new()
	view_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(view_wrap)
	view_wrap.add_child(_viewport_container)

	_viewport = SubViewport.new()
	_viewport.size = Vector2i(900, 600)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.own_world_3d = true
	_viewport_container.add_child(_viewport)

	_model_overlay = Control.new()
	_model_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_model_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view_wrap.add_child(_model_overlay)

	_model_status = Label.new()
	_model_status.text = ""
	_model_status.add_theme_color_override("font_color", _theme_muted)
	_model_status.add_theme_font_size_override("font_size", 12)
	_model_status.position = Vector2(14, 10)
	_model_overlay.add_child(_model_status)

	_model_overlay_label = Label.new()
	_model_overlay_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_model_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_model_overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_model_overlay_label.add_theme_color_override("font_color", _theme_text)
	_model_overlay_label.add_theme_font_size_override("font_size", 16)
	_model_overlay_label.text = ""
	_model_overlay.add_child(_model_overlay_label)

	_anim_controls = VBoxContainer.new()
	_anim_controls.add_theme_constant_override("separation", 4)
	box.add_child(_anim_controls)

	var team_row := HBoxContainer.new()
	team_row.add_theme_constant_override("separation", 6)
	_anim_controls.add_child(team_row)
	var tl := Label.new()
	tl.text = "队伍色"
	tl.add_theme_color_override("font_color", _theme_muted)
	team_row.add_child(tl)
	_team_toggle = Button.new()
	_team_toggle.text = "开"
	_team_toggle.toggle_mode = true
	_team_toggle.button_pressed = true
	_team_toggle.focus_mode = Control.FOCUS_NONE
	_team_toggle.toggled.connect(_on_team_toggled)
	team_row.add_child(_team_toggle)
	_team_swatch_box = HBoxContainer.new()
	_team_swatch_box.add_theme_constant_override("separation", 3)
	team_row.add_child(_team_swatch_box)
	for i in TEAM_COLORS.size():
		var c: Array = TEAM_COLORS[i]
		var b := Button.new()
		b.custom_minimum_size = Vector2(22, 22)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "队伍颜色 %d" % (i + 1)
		var sb := _flat(Color8(c[0], c[1], c[2]), Color(1, 1, 1, 0.25), 1, 4)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", _flat(Color8(c[0], c[1], c[2]).lightened(0.15), Color.WHITE, 1, 4))
		b.add_theme_stylebox_override("pressed", _flat(Color8(c[0], c[1], c[2]), Color.WHITE, 2, 4))
		b.pressed.connect(_on_team_swatch.bind(i))
		_team_swatch_box.add_child(b)
		_team_buttons.append(b)
	_update_team_swatch_selection()

	_anim_bar = HBoxContainer.new()
	_anim_bar.add_theme_constant_override("separation", 4)
	_anim_controls.add_child(_anim_bar)

	var al := Label.new()
	al.text = "动画"
	al.add_theme_color_override("font_color", _theme_muted)
	_anim_bar.add_child(al)

	_anim_select = OptionButton.new()
	_anim_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_anim_select.custom_minimum_size.x = 200
	_anim_select.item_selected.connect(_on_anim_selected)
	_anim_bar.add_child(_anim_select)

	_anim_play_btn = Button.new()
	_anim_play_btn.text = "暂停"
	_anim_play_btn.focus_mode = Control.FOCUS_NONE
	_anim_play_btn.pressed.connect(_toggle_anim_play)
	_anim_bar.add_child(_anim_play_btn)

	_anim_loop = Button.new()
	_anim_loop.text = "循环"
	_anim_loop.toggle_mode = true
	_anim_loop.button_pressed = true
	_anim_loop.focus_mode = Control.FOCUS_NONE
	_anim_bar.add_child(_anim_loop)

	var sp := Label.new()
	sp.text = "速度"
	sp.add_theme_color_override("font_color", _theme_muted)
	_anim_bar.add_child(sp)
	_anim_speed = HSlider.new()
	_anim_speed.min_value = 0.25
	_anim_speed.max_value = 2.0
	_anim_speed.step = 0.05
	_anim_speed.value = 1.0
	_anim_speed.custom_minimum_size.x = 100
	_anim_speed.value_changed.connect(_on_anim_speed)
	_anim_bar.add_child(_anim_speed)
	_anim_speed_label = Label.new()
	_anim_speed_label.text = "1.00×"
	_anim_speed_label.add_theme_color_override("font_color", _theme_muted)
	_anim_bar.add_child(_anim_speed_label)

	_preview_return_btn = Button.new()
	_preview_return_btn.text = "返回单位"
	_preview_return_btn.focus_mode = Control.FOCUS_NONE
	_preview_return_btn.visible = false
	_preview_return_btn.pressed.connect(_end_preview)
	_anim_bar.add_child(_preview_return_btn)

	var cat_row := HBoxContainer.new()
	cat_row.add_theme_constant_override("separation", 4)
	_anim_controls.add_child(cat_row)
	var first := true
	for label in ANIM_PATTERNS.keys():
		if not first:
			pass
		first = false
		var b := Button.new()
		b.text = label
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_play_anim_category.bind(label))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cat_row.add_child(b)
	_anim_controls.visible = false


func _build_right_panel(parent: Control) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 368
	parent.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	panel.add_child(col)

	var scroll := ScrollContainer.new()
	_detail_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	scroll.add_child(margin)
	_detail_box = VBoxContainer.new()
	_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_box.add_theme_constant_override("separation", 6)
	margin.add_child(_detail_box)

	# 底部指令面板：仿游戏 HUD，动态头像框（实时 3D 肖像）在命令卡网格左侧
	var hud_pad := MarginContainer.new()
	hud_pad.add_theme_constant_override("margin_left", 4)
	hud_pad.add_theme_constant_override("margin_right", 4)
	hud_pad.add_theme_constant_override("margin_top", 4)
	hud_pad.add_theme_constant_override("margin_bottom", 4)
	col.add_child(hud_pad)
	var hud := VBoxContainer.new()
	hud.add_theme_constant_override("separation", 4)
	hud_pad.add_child(hud)
	_card_head = HBoxContainer.new()
	_card_head.add_theme_constant_override("separation", 6)
	hud.add_child(_card_head)
	var card_title := Label.new()
	card_title.text = "命令卡"
	card_title.add_theme_color_override("font_color", _theme_accent)
	card_title.add_theme_font_size_override("font_size", 14)
	_card_head.add_child(card_title)
	_card_page_label = Label.new()
	_card_page_label.add_theme_color_override("font_color", _theme_muted)
	_card_page_label.add_theme_font_size_override("font_size", 12)
	_card_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_head.add_child(_card_page_label)
	_card_back = Button.new()
	_card_back.text = "返回"
	_card_back.focus_mode = Control.FOCUS_NONE
	_card_back.custom_minimum_size.x = 56
	_card_back.visible = false
	_card_back.pressed.connect(func() -> void: _show_card_page(""))
	_card_head.add_child(_card_back)
	var hud_row := HBoxContainer.new()
	hud_row.add_theme_constant_override("separation", 8)
	hud.add_child(hud_row)

	# 头像框是竖向长方形（宽高比同游戏 HUD 头像，约 5:8）
	_portrait_panel = PanelContainer.new()
	_portrait_panel.custom_minimum_size = Vector2(96, 152)
	_portrait_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_portrait_panel.add_theme_stylebox_override("panel", _flat(Color("#0a0f16"), _theme_border, 1, 0))
	_portrait_panel.visible = false
	hud_row.add_child(_portrait_panel)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(96, 152)
	_portrait_panel.add_child(holder)
	var pvc := SubViewportContainer.new()
	pvc.stretch = true
	pvc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(pvc)
	_portrait_viewport = SubViewport.new()
	_portrait_viewport.size = Vector2i(192, 304)
	_portrait_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	pvc.add_child(_portrait_viewport)
	_setup_portrait_world()
	_portrait_label = Label.new()
	_portrait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_portrait_label.add_theme_color_override("font_color", _theme_muted)
	_portrait_label.add_theme_font_size_override("font_size", 12)
	_portrait_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_portrait_label)

	_card_host = VBoxContainer.new()
	_card_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_host.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_card_host.add_theme_constant_override("separation", 4)
	hud_row.add_child(_card_host)


func _build_audio_bar(parent: Control) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = 168
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 5)
	box.add_child(head)
	var title := Label.new()
	title.text = "配音与音效"
	title.add_theme_color_override("font_color", _theme_accent)
	head.add_child(title)
	_sound_title = Label.new()
	_sound_title.add_theme_color_override("font_color", _theme_muted)
	head.add_child(_sound_title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var play_all := Button.new()
	play_all.text = "全部播放"
	play_all.focus_mode = Control.FOCUS_NONE
	play_all.pressed.connect(_play_all_sounds)
	head.add_child(play_all)
	var vol_label := Label.new()
	vol_label.text = "音量"
	vol_label.add_theme_color_override("font_color", _theme_muted)
	head.add_child(vol_label)
	var vol := HSlider.new()
	vol.min_value = 0
	vol.max_value = 1
	vol.step = 0.01
	vol.value = 0.85
	vol.custom_minimum_size.x = 100
	vol.value_changed.connect(func(v: float) -> void: _audio_player.volume_db = linear_to_db(maxf(v, 0.001)))
	head.add_child(vol)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_sound_flow = HFlowContainer.new()
	_sound_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sound_flow.add_theme_constant_override("h_separation", 6)
	_sound_flow.add_theme_constant_override("v_separation", 4)
	scroll.add_child(_sound_flow)

	_audio_player = AudioStreamPlayer.new()
	_audio_player.volume_db = linear_to_db(0.85)
	_audio_player.finished.connect(_on_sound_finished)
	add_child(_audio_player)


func _build_status_bar(parent: Control) -> void:
	var panel := PanelContainer.new()
	parent.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	_status_label = Label.new()
	_status_label.add_theme_color_override("font_color", _theme_muted)
	_status_label.add_theme_font_size_override("font_size", 12)
	row.add_child(_status_label)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	_build_label = Label.new()
	_build_label.add_theme_color_override("font_color", _theme_muted)
	_build_label.add_theme_font_size_override("font_size", 12)
	row.add_child(_build_label)
	var export_btn := Button.new()
	export_btn.text = "导出当前单位"
	export_btn.focus_mode = Control.FOCUS_NONE
	export_btn.pressed.connect(_open_export_dialog)
	row.add_child(export_btn)


func _build_model_overlay() -> void:
	pass


func _build_loading_overlay() -> void:
	# Separate full-window overlay used while the catalog is rebuilt.
	pass


func _build_settings_dialog() -> void:
	_settings_dialog = AcceptDialog.new()
	_settings_dialog.theme = theme
	_settings_dialog.title = "设置"
	_settings_dialog.min_size = Vector2i(720, 220)
	add_child(_settings_dialog)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_settings_dialog.add_child(box)

	var l1 := Label.new()
	l1.text = "星际2客户端目录（包含 .build.info 的 StarCraft II 文件夹）"
	box.add_child(l1)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	_client_edit = LineEdit.new()
	_client_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_client_edit)
	var browse := Button.new()
	browse.text = "浏览…"
	browse.pressed.connect(_browse_client_dir)
	row.add_child(browse)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	box.add_child(row2)
	var clear_cache := Button.new()
	clear_cache.text = "清空素材缓存"
	clear_cache.pressed.connect(_clear_cache)
	row2.add_child(clear_cache)
	var rescans := Button.new()
	rescans.text = "重新扫描 GameData"
	rescans.pressed.connect(_start_catalog_rebuild)
	row2.add_child(rescans)

	_settings_dialog.confirmed.connect(_save_client_path)


func _browse_client_dir() -> void:
	var dlg := FileDialog.new()
	dlg.theme = theme
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.title = "选择星际2客户端目录"
	dlg.dir_selected.connect(func(dir: String) -> void:
		_client_edit.text = dir
		dlg.queue_free()
	)
	add_child(dlg)
	dlg.popup_centered(Vector2i(800, 600))


func _open_settings() -> void:
	_client_edit.text = _storage_path
	_settings_dialog.popup_centered(Vector2i(760, 240))


func _save_client_path() -> void:
	var p := _client_edit.text.strip_edges()
	if p != "" and FileAccess.file_exists(p.path_join(".build.info")):
		_storage_path = p
		_storage_build = _read_client_build()
		_settings.set_value("client", "path", p)
		_settings.save("user://settings.cfg")
		_update_status()
		if _catalog_build != _storage_build and _catalog_build > 0:
			_start_catalog_rebuild()


# ---------------------------------------------------------------- catalog

func _load_catalog() -> void:
	var p := _data_dir.path_join("catalog.json")
	if not FileAccess.file_exists(p):
		p = "res://data/catalog.json"
	if not FileAccess.file_exists(p):
		_catalog = {"build": 0, "profiles": {}}
		return
	var text := FileAccess.get_file_as_string(p)
	var parsed = JSON.parse_string(text)
	_catalog = parsed if parsed is Dictionary else {"build": 0, "profiles": {}}


func _detect_storage_path() -> String:
	var saved := str(_settings.get_value("client", "path", ""))
	var candidates: Array[String] = []
	if saved != "":
		candidates.append(saved)
	candidates.append_array([
		"D:/星际争霸2/StarCraft II",
		"D:/StarCraft II",
		"C:/Program Files (x86)/StarCraft II",
		"C:/Program Files/StarCraft II",
		"D:/Games/StarCraft II",
	])
	for p in candidates:
		if FileAccess.file_exists(p.path_join(".build.info")):
			return p
	return ""


func _read_client_build() -> int:
	if _storage_path == "":
		return 0
	var text := FileAccess.get_file_as_string(_storage_path.path_join(".build.info"))
	if text == "":
		return 0
	var lines := text.split("\n", false)
	if lines.size() < 2:
		return 0
	var cols := lines[1].split("|")
	if cols.size() <= 12:
		return 0
	var ver := cols[12]
	var parts := ver.split(".")
	return int(parts[parts.size() - 1]) if parts.size() > 0 else 0


func _update_status() -> void:
	var prof: Dictionary = _catalog.get("profiles", {}).get(_profile_id, {})
	var total := 0
	for p in _catalog.get("profiles", {}).values():
		total += int(p.get("units", []).size())
	_status_label.text = "目录 %d 单位 · 当前 %d · 目录版本 %s" % [
		total, int(prof.get("units", []).size()), str(_catalog_build)]
	_build_label.text = ("客户端版本 %s" % str(_storage_build)) if _storage_build > 0 else "未找到客户端"
	_client_label.text = _storage_path if _storage_path != "" else "未设置客户端目录"


func _set_profile(profile_id: String) -> void:
	_profile_id = profile_id
	_settings.set_value("ui", "profile", profile_id)
	for mid in _mode_buttons.keys():
		var mb: Button = _mode_buttons[mid]
		mb.set_pressed_no_signal(mid == profile_id)
	var prof: Dictionary = _catalog.get("profiles", {}).get(profile_id, {})
	_units = prof.get("units", [])
	_apply_display_names()
	_commander_row.visible = profile_id == "coop"
	_rebuild_commander_filter()
	_update_status()
	_rebuild_list()


func _apply_display_names() -> void:
	var counts := {}
	for u in _units:
		var n := str(u.get("name", ""))
		counts[n] = int(counts.get(n, 0)) + 1
	for u in _units:
		var n := str(u.get("name", ""))
		u["display_name"] = n if int(counts.get(n, 0)) <= 1 else "%s · %s" % [n, str(u.get("id", ""))]


func _disp_name(u: Dictionary) -> String:
	return str(u.get("display_name", u.get("name", u.get("id", ""))))


func _rebuild_commander_filter() -> void:
	_commander_filter.clear()
	_commander_filter.add_item("全部指挥官")
	var seen := {}
	for u in _units:
		var cmds: Array = u.get("commanders", [])
		if cmds.is_empty():
			var c0 := str(u.get("commander", ""))
			if c0 != "":
				cmds = [c0]
		for c in cmds:
			var cs := str(c)
			if cs != "" and not seen.has(cs):
				seen[cs] = true
				_commander_filter.add_item(cs)
	_commander_filter.select(0)


func _rebuild_list() -> void:
	if _units.is_empty():
		_filtered = []
	else:
		var q := _search_edit.text.strip_edges().to_lower()
		var race_idx := _race_filter.selected
		var cat_idx := _category_filter.selected
		var commander := _commander_filter.get_item_text(_commander_filter.selected) if _commander_filter.selected > 0 else ""
		var race_filter: String = ["", "terran", "zerg", "protoss", "neutral"][maxi(race_idx, 0)]
		var cat_filter: String = ["", "unit", "building"][maxi(cat_idx, 0)]
		_filtered = []
		for u in _units:
			if race_filter != "" and str(u.get("race", "")) != race_filter:
				continue
			if cat_filter != "" and str(u.get("category", "")) != cat_filter:
				continue
			if commander != "":
				var cmds: Array = u.get("commanders", [])
				if cmds.is_empty():
					cmds = [str(u.get("commander", ""))]
				if not cmds.has(commander):
					continue
			if q != "":
				var hay := (str(u.get("name", "")) + " " + str(u.get("nameEn", "")) + " " + str(u.get("id", ""))).to_lower()
				if hay.find(q) < 0:
					continue
			_filtered.append(u)
	_count_label.text = "显示 %d / %d 个单位" % [_filtered.size(), _units.size()]
	if _unit_grid.visible:
		_rebuild_grid()
	else:
		_rebuild_tree()


func _rebuild_tree() -> void:
	_unit_tree.clear()
	var groups := {}
	for u in _filtered:
		var race := str(u.get("race", "neutral"))
		var cat := str(u.get("category", "unit"))
		var gkey := race + "|" + cat
		if not groups.has(gkey):
			groups[gkey] = []
		groups[gkey].append(u)
	var order := ["terran", "zerg", "protoss", "neutral"]
	for race in order:
		for cat in ["unit", "building"]:
			var gkey: String = race + "|" + cat
			var list: Array = groups.get(gkey, [])
			if list.is_empty():
				continue
			var root := _unit_tree.create_item()
			root.set_text(0, "%s · %s  (%d)" % [RACE_LABEL.get(race, race), CATEGORY_LABEL.get(cat, cat), list.size()])
			root.set_selectable(0, false)
			root.set_custom_color(0, RACE_COLOR.get(race, _theme_muted))
			root.set_custom_color(1, _theme_muted)
			for u in list:
				var it := _unit_tree.create_item(root)
				it.set_text(0, _disp_name(u))
				it.set_text(1, str(u.get("id", "")))
				it.set_custom_color(1, _theme_muted)
				it.set_metadata(0, u)
				var tex := _unit_icon(u)
				if tex:
					it.set_icon(0, tex)
				if str(u.get("id", "")) == _current_key:
					it.select(0)


func _rebuild_grid() -> void:
	_unit_grid.clear()
	for u in _filtered:
		var tex := _unit_icon(u)
		var idx := _unit_grid.add_item(_disp_name(u), tex if tex else null)
		_unit_grid.set_item_metadata(idx, u)
		_unit_grid.set_item_tooltip(idx, "%s  %s" % [u.get("name", ""), u.get("id", "")])
		if str(u.get("id", "")) == _current_key:
			_unit_grid.select(idx)


func _on_tree_selected() -> void:
	var it := _unit_tree.get_selected()
	if it == null:
		return
	var meta = it.get_metadata(0)
	if meta is Dictionary and not meta.is_empty():
		_select_unit(meta)


func _on_grid_selected(index: int) -> void:
	var meta = _unit_grid.get_item_metadata(index)
	if meta is Dictionary and not meta.is_empty():
		_select_unit(meta)


func _on_grid_toggled(on: bool) -> void:
	_grid_toggle.text = "列表" if on else "网格"
	_unit_tree.visible = not on
	_unit_grid.visible = on
	_rebuild_list()


func _has_unit(key: String) -> bool:
	for u in _units:
		if str(u.get("id", "")) == key:
			return true
	return false


func _select_by_key(key: String) -> void:
	for u in _units:
		if str(u.get("id", "")) == key:
			_select_unit(u)
			return


func _on_mode_pressed(profile_id: String) -> void:
	_set_profile(profile_id)
	if not _filtered.is_empty():
		_select_unit(_filtered[0])


# ---------------------------------------------------------------- details

func _select_unit(unit: Dictionary) -> void:
	_preview_mode = false
	_preview_anim = ""
	if _preview_return_btn:
		_preview_return_btn.visible = false
	_current_unit = unit
	_current_key = str(unit.get("id", ""))
	_settings.set_value("ui", "last_unit", _current_key)
	_update_details(unit)
	_update_sounds(unit)
	_request_model(unit)
	if _unit_grid.visible:
		_rebuild_grid()


func _preview_related_model(model: Dictionary, anim: String = "") -> void:
	if not (model is Dictionary):
		return
	if str(model.get("m3", "")) == "":
		_status_label.text = "该模型没有可用的 m3 文件"
		return
	if _storage_path == "":
		_show_model_overlay("未找到星际2客户端，无法提取模型")
		return
	var m3 := str(model.get("m3", ""))
	var key := "preview_v%d_" % CACHE_VERSION + str(m3.hash()) + "_" + _safe(m3.get_file())
	var pseudo := {
		"id": key,
		"name": str(model.get("label", model.get("modelId", "模型"))),
		"model": model,
		"sounds": [],
		"icon": {},
	}
	_preview_mode = true
	_preview_anim = anim
	_preview_name = str(model.get("label", model.get("modelId", "模型")))
	if _preview_return_btn:
		_preview_return_btn.visible = true
	if _extract_pid != -1:
		_extract_queue = [[key, pseudo]]
		return
	_start_extract(key, pseudo)


func _end_preview() -> void:
	_preview_mode = false
	_preview_anim = ""
	if _preview_return_btn:
		_preview_return_btn.visible = false
	if not _current_unit.is_empty():
		_select_unit(_current_unit)


func _update_details(u: Dictionary) -> void:
	for child in _detail_box.get_children():
		child.queue_free()

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_detail_box.add_child(head)

	_detail_icon = TextureRect.new()
	_detail_icon.custom_minimum_size = Vector2(104, 104)
	_detail_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_detail_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_detail_icon.texture = _unit_icon(u)
	head.add_child(_detail_icon)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(info)
	_detail_name = Label.new()
	_detail_name.text = _disp_name(u)
	_detail_name.add_theme_font_size_override("font_size", 22)
	_detail_name.add_theme_color_override("font_color", Color.WHITE)
	_detail_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(_detail_name)
	_detail_sub = Label.new()
	_detail_sub.text = str(u.get("id", ""))
	_detail_sub.add_theme_color_override("font_color", _theme_muted)
	info.add_child(_detail_sub)
	var tags := HBoxContainer.new()
	tags.add_theme_constant_override("separation", 4)
	info.add_child(tags)
	tags.add_child(_tag(str(u.get("raceLabel", "")), RACE_COLOR.get(str(u.get("race", "")), _theme_muted)))
	tags.add_child(_tag(CATEGORY_LABEL.get(str(u.get("category", "")), ""), _theme_accent))
	var cmds: Array = u.get("commanders", [])
	if cmds.is_empty() and str(u.get("commander", "")) != "":
		cmds = [str(u.get("commander", ""))]
	if not cmds.is_empty():
		var cmdtxt := ""
		for i in mini(cmds.size(), 2):
			if i > 0:
				cmdtxt += "、"
			cmdtxt += str(cmds[i])
		if cmds.size() > 2:
			cmdtxt += " 等"
		var cmdtag := _tag(cmdtxt, Color("#c9a227"))
		cmdtag.tooltip_text = "、".join(cmds)
		tags.add_child(cmdtag)

	_add_command_card(u)

	var stats: Dictionary = u.get("stats", {})
	_section("基础属性")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 3)
	_detail_box.add_child(grid)
	_row(grid, "生命", str(int(stats.get("life", 0))))
	if int(stats.get("shields", 0)) > 0:
		_row(grid, "护盾", str(int(stats.get("shields", 0))))
	if int(stats.get("energy", 0)) > 0:
		_row(grid, "能量", str(int(stats.get("energy", 0))))
	var armor := int(stats.get("lifeArmor", 0))
	var armor_name := str(stats.get("armorName", ""))
	_row(grid, "护甲", "%d  %s" % [armor, armor_name])
	_row(grid, "移动速度", _num(stats.get("speed", 0)))
	_row(grid, "视野", _num(stats.get("sight", 0)))
	_row(grid, "半径", _num(stats.get("radius", 0)))
	var supply_cost := float(stats.get("supplyCost", 0))
	var supply_prov := float(stats.get("supplyProvided", 0))
	if supply_cost > 0.0:
		_row(grid, "占用补给", _num(supply_cost))
	if supply_prov > 0.0:
		_row(grid, "提供补给", _num(supply_prov))
	var minerals := int(stats.get("minerals", 0))
	var vespene := int(stats.get("vespene", 0))
	if minerals > 0 or vespene > 0:
		_row(grid, "造价", "%d 矿 / %d 气" % [minerals, vespene])
	var bt = stats.get("buildTime", null)
	if bt != null:
		_row(grid, "建造/训练时间", "%s 秒" % _num(bt))
	var attrs: Array = stats.get("attributes", [])
	var attr_names: Array[String] = []
	for a in attrs:
		attr_names.append(ATTRIBUTE_LABEL.get(str(a), str(a)))
	if not attr_names.is_empty():
		_row(grid, "属性", "、".join(attr_names))
	var planes: Array = stats.get("planes", [])
	var plane_names: Array[String] = []
	for p in planes:
		plane_names.append(PLANE_LABEL.get(str(p), str(p)))
	if not plane_names.is_empty():
		_row(grid, "移动类型", "、".join(plane_names))

	var weapons: Array = u.get("weapons", [])
	if not weapons.is_empty():
		_section("武器")
		for w in weapons:
			var wbox := VBoxContainer.new()
			wbox.add_theme_constant_override("separation", 1)
			_detail_box.add_child(wbox)
			var wn := Label.new()
			wn.text = str(w.get("name", w.get("id", "")))
			wn.add_theme_color_override("font_color", Color.WHITE)
			wbox.add_child(wn)
			var parts: Array[String] = []
			if w.get("damage") != null:
				parts.append("伤害 %s" % _num(w.get("damage")))
			if w.get("range") != null and float(w.get("range", 0)) > 0:
				parts.append("射程 %s" % _num(w.get("range")))
			if w.get("period") != null and float(w.get("period", 0)) > 0:
				parts.append("周期 %s 秒" % _num(w.get("period")))
			if w.get("dps") != null:
				parts.append("DPS %s" % _num(w.get("dps")))
			var target_names: Array[String] = []
			for t in w.get("targets", []):
				target_names.append(str(t))
			if not target_names.is_empty():
				parts.append("目标 " + "、".join(target_names))
			var wd := Label.new()
			wd.text = " · ".join(parts)
			wd.add_theme_color_override("font_color", _theme_muted)
			wd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			wbox.add_child(wd)
			_add_related_models(wbox, w.get("models", []))

	var abilities: Array = u.get("abilities", [])
	if not abilities.is_empty():
		_section("技能")
		for a in abilities:
			var av := VBoxContainer.new()
			av.add_theme_constant_override("separation", 1)
			_detail_box.add_child(av)
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 6)
			av.add_child(h)
			var ability_icon: Dictionary = a.get("icon", {}) if a.get("icon", null) is Dictionary else {}
			var icon_path := _icon_path_for(str(ability_icon.get("file", "")))
			if icon_path != "" and FileAccess.file_exists(icon_path):
				var tr := TextureRect.new()
				tr.custom_minimum_size = Vector2(22, 22)
				tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				tr.texture = _load_texture(icon_path)
				h.add_child(tr)
			var al := Label.new()
			al.text = str(a.get("name", a.get("id", "")))
			al.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(al)
			_add_related_models(av, a.get("models", []))

	var deaths: Array = u.get("deaths", [])
	if not deaths.is_empty():
		_section("死亡动画")
		_add_related_models(_detail_box, deaths)

	var model: Dictionary = u.get("model", {})
	var mp := str(model.get("m3", ""))
	if mp != "":
		var ml := Label.new()
		ml.text = "模型: " + mp.get_file()
		ml.add_theme_color_override("font_color", _theme_muted)
		ml.add_theme_font_size_override("font_size", 11)
		_detail_box.add_child(ml)
	_show_portrait(u)


func _add_related_models(parent: Control, models: Array) -> void:
	for m in models:
		if not (m is Dictionary):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		parent.add_child(row)
		var label := Label.new()
		var kind := str(m.get("kind", ""))
		var name := str(m.get("label", m.get("modelId", "")))
		var file := str(m.get("m3", "")).get_file()
		label.text = "%s: %s  (%s)" % [kind if kind != "" else "模型", name, file]
		label.add_theme_color_override("font_color", _theme_muted)
		label.add_theme_font_size_override("font_size", 11)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.tooltip_text = str(m.get("m3", ""))
		row.add_child(label)
		var btn := Button.new()
		btn.text = "预览"
		btn.custom_minimum_size.x = 48
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_preview_related_model.bind(m, str(m.get("previewAnim", ""))))
		row.add_child(btn)


func _add_command_card(u: Dictionary) -> void:
	_card_pages = u.get("cards", [])
	_card_grid = null
	for child in _card_host.get_children():
		child.queue_free()
	if _card_pages.is_empty():
		_card_head.visible = false
		var empty := Label.new()
		empty.text = "该单位没有命令卡布局"
		empty.add_theme_color_override("font_color", _theme_muted)
		empty.add_theme_font_size_override("font_size", 12)
		_card_host.add_child(empty)
		return
	_card_head.visible = true
	_card_grid = GridContainer.new()
	_card_grid.columns = 5
	_card_grid.add_theme_constant_override("h_separation", 4)
	_card_grid.add_theme_constant_override("v_separation", 4)
	_card_host.add_child(_card_grid)
	_show_card_page("")


func _show_card_page(page_id: String) -> void:
	if _card_grid == null:
		return
	var page: Dictionary = {}
	for p in _card_pages:
		if p is Dictionary and str(p.get("id", "")) == page_id:
			page = p
			break
	if page.is_empty() and page_id != "":
		page_id = ""
		for p in _card_pages:
			if p is Dictionary and str(p.get("id", "")) == "":
				page = p
				break
	_card_page_id = page_id
	if _card_page_label:
		_card_page_label.text = "面板: " + str(page.get("label", "主面板"))
	if _card_back:
		_card_back.visible = page_id != ""
	for child in _card_grid.get_children():
		child.queue_free()
	var by_slot := {}
	for c in page.get("buttons", []):
		if c is Dictionary:
			by_slot["%d,%d" % [int(c.get("row", -1)), int(c.get("col", -1))]] = c
	for row in 3:
		for col in 5:
			var key := "%d,%d" % [row, col]
			if by_slot.has(key):
				_card_grid.add_child(_make_card_button(by_slot[key]))
			else:
				var slot := PanelContainer.new()
				slot.custom_minimum_size = Vector2(48, 48)
				slot.add_theme_stylebox_override("panel", _flat(Color("#0a1018"), Color("#1b2836"), 1, 4))
				_card_grid.add_child(slot)


func _make_card_button(card: Dictionary) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(48, 48)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = _card_tooltip(card)
	b.add_theme_stylebox_override("normal", _flat(Color("#0f1823"), Color("#283a4e"), 1, 4))
	b.add_theme_stylebox_override("hover", _flat(Color("#17273a"), _theme_accent, 1, 4))
	b.add_theme_stylebox_override("pressed", _flat(Color("#1d3550"), _theme_accent, 2, 4))
	var icon: Dictionary = card.get("icon", {}) if card.get("icon", null) is Dictionary else {}
	var path := _icon_path_for(str(icon.get("file", "")))
	var tex: Texture2D = null
	if path != "" and FileAccess.file_exists(path):
		tex = _load_texture(path)
	if tex != null:
		b.icon = tex
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	else:
		var name := str(card.get("name", card.get("face", "?")))
		b.text = name.substr(0, 2)
		b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(_on_card_clicked.bind(card))
	return b


func _on_card_clicked(card: Dictionary) -> void:
	var morph: Dictionary = card.get("morph", {}) if card.get("morph", null) is Dictionary else {}
	if not morph.is_empty() and morph.get("model", null) is Dictionary:
		_status_label.text = "播放变形动画: %s" % str(morph.get("anim", ""))
		_preview_related_model(morph.get("model"), str(morph.get("anim", "")))
		return
	var ctype := str(card.get("type", ""))
	var submenu := str(card.get("submenu", ""))
	if ctype == "Submenu" and submenu != "":
		_show_card_page(submenu)
	elif ctype == "CancelSubmenu":
		_show_card_page("")
	else:
		if _try_play_transform(card):
			return
		if _play_command_anim(card):
			return
		var name := str(card.get("name", card.get("face", "")))
		var cmd := str(card.get("cmd", ""))
		_status_label.text = "命令: %s %s" % [name, cmd]


## 命令卡按钮 → 3D 预览动画：
## 移动/巡逻 → 行走；停止/原地防御 → 待机；攻击 → 攻击动画及全部开火变体；
## 其他能力（技能）→ 对应的施法/技能动画。
func _play_command_anim(card: Dictionary) -> bool:
	if _anim_player == null:
		return false
	var cmd := str(card.get("cmd", ""))
	var face := str(card.get("face", ""))
	var label := str(card.get("name", face))
	var comma := cmd.find(",")
	var abil := (cmd.substr(0, comma) if comma >= 0 else cmd).strip_edges().to_lower()
	var act := (cmd.substr(comma + 1) if comma >= 0 else "").strip_edges().to_lower()
	var fl := face.to_lower()
	if abil == "stop" or fl == "stop":
		return _cmd_anim_idle("停止")
	if abil == "move" and (act == "move" or act == "patrol"):
		return _cmd_anim_move(label)
	if abil == "move" and act == "holdpos":
		return _cmd_anim_idle("原地防御")
	if abil == "attack" or fl.begins_with("attack"):
		return _cmd_anim_attack(label)
	# 建造 / 工作类按钮 → 工作动画（SCV 的 Work、神族/虫族的 Stand Work 等）
	if abil.find("build") >= 0:
		return _cmd_anim_work(label)
	if abil != "":
		return _cmd_anim_ability(abil, fl, label)
	return false


func _cmd_anim_idle(label: String) -> bool:
	_cmd_playlist.clear()
	_cmd_playlist_index = 0
	var found := _find_anim(["stand_full", "stand", "idle"])
	if found == "":
		_anim_player.stop()
		_anim_playing_name = ""
		_status_label.text = "%s：已停止" % label
		return true
	_select_anim_dropdown(found)
	_play_anim_clip(found, true)
	_status_label.text = "%s：%s" % [label, found]
	return true


func _cmd_anim_move(label: String) -> bool:
	_cmd_playlist.clear()
	_cmd_playlist_index = 0
	var found := _find_anim(["walk_full", "run_full", "fly walk_full", "fly walk"])
	if found == "":
		for n in _anim_names():
			var ln := str(n).to_lower()
			if ln.begins_with("walk") and ln.find("start") < 0 and ln.find("end") < 0:
				found = str(n)
				break
	if found == "":
		found = _find_anim(["walk", "run"])
	if found == "":
		_status_label.text = "%s：该单位没有移动动画" % label
		return false
	_select_anim_dropdown(found)
	_play_anim_clip(found, true)
	_status_label.text = "%s动画: %s" % [label, found]
	return true


func _cmd_anim_attack(label: String) -> bool:
	var names := _anim_names()
	var primary := _find_anim(["attack_full", "attack", "attack 01_full"])
	if primary == "":
		_status_label.text = "%s：该单位没有攻击动画" % label
		return false
	# 开火变体：Attack 01/02…、Attack Superior/Inferior 等，依次连播展示
	var extras: Array[String] = []
	for n in names:
		var ln := str(n).to_lower()
		if str(n) == primary or not ln.begins_with("attack"):
			continue
		if ln.begins_with("attack start") or ln.begins_with("attack end") or ln.begins_with("attack ready") or ln.find("channel") >= 0:
			continue
		extras.append(str(n))
	extras.sort()
	if extras.is_empty():
		_cmd_playlist.clear()
		_cmd_playlist_index = 0
		_select_anim_dropdown(primary)
		_play_anim_clip(primary, true)
		_status_label.text = "%s动画: %s" % [label, primary]
		return true
	var list: Array[String] = [primary]
	for n in extras:
		list.append(n)
	_cmd_playlist = list
	_cmd_playlist_index = 0
	_cmd_anim_label = "%s动画" % label
	_play_playlist_item()
	return true


func _cmd_anim_work(label: String) -> bool:
	_cmd_playlist.clear()
	_cmd_playlist_index = 0
	var found := _find_anim(["work_full", "stand work_full", "work a_full", "work", "stand work"])
	if found == "":
		_status_label.text = "%s：没有找到建造/工作动画" % label
		return false
	_select_anim_dropdown(found)
	_play_anim_clip(found, true)
	_status_label.text = "%s：%s" % [label, found]
	return true


func _cmd_anim_ability(abil: String, face_l: String, label: String) -> bool:
	_cmd_playlist.clear()
	_cmd_playlist_index = 0
	var names := _anim_names()
	var found := ""
	# 1) 动画名以技能 ID / 按钮 face 开头（如 Charge → Charge_full）
	var keys: Array[String] = []
	for k in [abil, face_l]:
		if k != "" and not keys.has(k):
			keys.append(k)
	for k in keys:
		for n in names:
			var ln := str(n).to_lower()
			if ln.begins_with("attack") or ln.begins_with("walk") or ln.begins_with("spell"):
				continue
			if ln == k + "_full" or ln == k or ln.begins_with(k + " ") or ln.begins_with(k + "_"):
				found = str(n)
				break
		if found != "":
			break
	# 2) 通用施法动画：Spell / Spell A / Cast
	if found == "":
		var prefs: Array[String] = ["spell_full", "spell", "spell a_full", "spell b_full", "spell c_full", "spell 01_full", "cast_full", "cast", "stand spell_full", "channel_full"]
		for p in prefs:
			for n in names:
				if str(n).to_lower() == p:
					found = str(n)
					break
			if found != "":
				break
	if found == "":
		for n in names:
			var ln := str(n).to_lower()
			if ln.find("spell") >= 0 and ln.find("end") < 0 and ln.find("start") < 0:
				found = str(n)
				break
	if found == "":
		_status_label.text = "%s：没有找到对应的技能动画" % label
		return false
	_select_anim_dropdown(found)
	_play_anim_clip(found, true)
	_status_label.text = "%s（%s）技能动画: %s" % [label, abil, found]
	return true


func _try_play_transform(card: Dictionary) -> bool:
	if _anim_player == null:
		return false
	var text := (str(card.get("cmd", "")) + " " + str(card.get("face", "")) + " " + str(card.get("name", ""))).to_lower()
	var patterns: Array[String] = []
	if text.find("siege") >= 0:
		patterns = ["siege", "siege mode", "morph"]
	elif text.find("assault") >= 0 or text.find("fighter") >= 0 or text.find("机甲") >= 0 or text.find("战机") >= 0:
		patterns = ["assault", "fighter", "morph"]
	elif text.find("burrow") >= 0 or text.find("unburrow") >= 0 or text.find("潜地") >= 0:
		patterns = ["burrow", "unburrow", "morph"]
	elif text.find("lift") >= 0 or text.find("land") >= 0 or text.find("起飞") >= 0 or text.find("降落") >= 0:
		patterns = ["liftoff", "land", "morph"]
	elif text.find("deploy") >= 0 or text.find("uproot") >= 0 or text.find("root") >= 0:
		patterns = ["deploy", "uproot", "root", "morph"]
	else:
		return false
	var found := _find_anim(patterns)
	if found == "":
		return false
	_anim_loop.button_pressed = false
	for i in _anim_select.item_count:
		if _anim_select.get_item_text(i) == found:
			_anim_select.select(i)
			break
	_play_anim_name(found)
	_status_label.text = "播放变形动画: " + found
	return true


func _card_tooltip(card: Dictionary) -> String:
	var parts: Array[String] = []
	var name := str(card.get("name", ""))
	if name != "":
		parts.append(name)
	var face := str(card.get("face", ""))
	if face != "" and face != name:
		parts.append(face)
	var tip := str(card.get("tooltip", ""))
	if tip != "" and tip != name:
		parts.append(tip)
	var cmd := str(card.get("cmd", ""))
	if cmd != "":
		parts.append("命令: " + cmd)
	var ctype := str(card.get("type", ""))
	if ctype == "Submenu":
		parts.append("点击打开子菜单")
	elif ctype == "CancelSubmenu":
		parts.append("返回主面板")
	return "\n".join(parts)


func _tag(text: String, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = color.darkened(0.65)
	sb.border_color = color
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", color)
	p.add_child(l)
	return p


func _section(title: String) -> void:
	var sp := Control.new()
	sp.custom_minimum_size.y = 4
	_detail_box.add_child(sp)
	var l := Label.new()
	l.text = title
	l.add_theme_color_override("font_color", _theme_accent)
	l.add_theme_font_size_override("font_size", 14)
	_detail_box.add_child(l)


func _row(grid: GridContainer, label: String, value: String) -> void:
	var l := Label.new()
	l.text = label
	l.add_theme_color_override("font_color", _theme_muted)
	grid.add_child(l)
	var v := Label.new()
	v.text = value
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(v)


func _num(v) -> String:
	if v == null:
		return "—"
	var f := float(v)
	if abs(f - round(f)) < 0.001:
		return str(int(round(f)))
	return "%.2f" % f


func _unit_icon(u: Dictionary) -> Texture2D:
	var key := str(u.get("id", ""))
	if _unit_icon_cache.has(key):
		return _unit_icon_cache[key]
	var icon: Dictionary = u.get("icon", {}) if u.get("icon", null) is Dictionary else {}
	var tex: Texture2D = null
	var p := _icon_path_for(str(icon.get("file", "")))
	if p != "" and FileAccess.file_exists(p):
		tex = _load_texture(p)
	if tex == null:
		tex = _placeholder_icon(str(u.get("race", "neutral")))
	_unit_icon_cache[key] = tex
	return tex


func _icon_path_for(file: String) -> String:
	if file == "":
		return ""
	return _data_dir.path_join(file)


func _load_texture(path: String) -> Texture2D:
	if _texture_cache.has(path):
		return _texture_cache[path]
	var img := Image.load_from_file(path)
	if img == null:
		return null
	var tex := ImageTexture.create_from_image(img)
	_texture_cache[path] = tex
	return tex


func _placeholder_icon(race: String) -> Texture2D:
	var c: Color = RACE_COLOR.get(race, Color("#5c6b7a"))
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(c.darkened(0.45))
	img.fill_rect(Rect2i(4, 4, 56, 56), c.darkened(0.15))
	img.fill_rect(Rect2i(8, 8, 48, 48), c.darkened(0.55))
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- 3D viewport

func _setup_3d() -> void:
	_world = Node3D.new()
	_viewport.add_child(_world)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#0b1018")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#9fb4cc")
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_world.add_child(env)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48, -35, 0)
	key.light_color = Color("#fff1dc")
	key.light_energy = 1.4
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 60
	_world.add_child(key)

	var fill := OmniLight3D.new()
	fill.position = Vector3(-4, 4, -3)
	fill.light_color = Color("#7fb7ff")
	fill.light_energy = 0.8
	fill.omni_range = 20
	_world.add_child(fill)

	_ground = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	_ground.mesh = plane
	var mat := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 base_color : source_color = vec4(0.055, 0.075, 0.105, 1.0);
uniform vec4 line_color : source_color = vec4(0.16, 0.26, 0.36, 1.0);
void fragment() {
	vec2 uv = UV * 60.0;
	vec2 g = abs(fract(uv - 0.5) - 0.5) / max(fwidth(uv), vec2(0.0001));
	float l = 1.0 - min(min(g.x, g.y), 1.0);
	vec3 c = mix(base_color.rgb, line_color.rgb, l * 0.55);
	ALBEDO = c;
}
"""
	mat.shader = shader
	_ground.material_override = mat
	_world.add_child(_ground)

	# 空中单位下方的柔和投影，提示悬浮高度
	_air_shadow = MeshInstance3D.new()
	var shadow_plane := PlaneMesh.new()
	shadow_plane.size = Vector2(1.0, 1.0)
	_air_shadow.mesh = shadow_plane
	var shadow_mat := ShaderMaterial.new()
	var shadow_shader := Shader.new()
	shadow_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 shadow_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float shadow_alpha = 0.55;
void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	ALBEDO = shadow_color.rgb;
	ALPHA = shadow_alpha * smoothstep(1.0, 0.1, d);
}
"""
	shadow_mat.shader = shadow_shader
	_air_shadow.material_override = shadow_mat
	_air_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_air_shadow.visible = false
	_world.add_child(_air_shadow)

	_model_root = Node3D.new()
	_world.add_child(_model_root)

	_camera = Camera3D.new()
	_camera.fov = 42
	_camera.near = 0.02
	_camera.far = 500
	_world.add_child(_camera)
	_update_camera()


func _update_camera() -> void:
	if _camera == null:
		return
	var basis := Basis.from_euler(Vector3(_pitch, _yaw, 0))
	var dir := basis * Vector3(0, 0, 1)
	_camera.global_position = _target + dir * _distance
	_camera.look_at(_target, Vector3.UP)


func _on_viewport_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			_last_mouse = mb.position
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_panning = mb.pressed
			_last_mouse = mb.position
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_distance = maxf(_distance * 0.88, 0.2)
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_distance = minf(_distance * 1.14, 80.0)
			_update_camera()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var delta := mm.position - _last_mouse
		_last_mouse = mm.position
		if _dragging:
			_yaw -= delta.x * 0.008
			_pitch = clampf(_pitch - delta.y * 0.008, deg_to_rad(-82), deg_to_rad(82))
			_update_camera()
		elif _panning:
			var right := _camera.global_transform.basis.x
			var up := _camera.global_transform.basis.y
			_target -= right * delta.x * _distance * 0.0015
			_target += up * delta.y * _distance * 0.0015
			_update_camera()


func _unit_cache_key(u: Dictionary) -> String:
	return "%s_v%d_%s_%s" % [str(_catalog_build), CACHE_VERSION, _profile_id, str(u.get("id", ""))]


func _request_model(u: Dictionary) -> void:
	var key := _unit_cache_key(u)
	if key == _extract_key and FileAccess.file_exists(_extract_dir.path_join("model.glb")):
		return
	if _extract_pid != -1:
		_extract_queue = [[key, u]]
		return
	_start_extract(key, u)


func _start_extract(key: String, u: Dictionary) -> void:
	if _scan_pid != -1:
		_show_model_overlay("正在重建 GameData 目录，请稍候…")
		return
	_extract_key = key
	_extract_unit = u
	_extract_dir = _cache_dir.path_join("units").path_join(_safe(key))
	var job_path := _extract_dir.path_join("job.json")
	var result_path := _extract_dir.path_join("result.json")
	DirAccess.make_dir_recursive_absolute(_extract_dir)
	if FileAccess.file_exists(_extract_dir.path_join("model.glb")) and FileAccess.file_exists(result_path):
		_load_model_result(_extract_dir)
		return
	if _storage_path == "":
		_show_model_overlay("未找到星际2客户端，无法提取模型")
		return
	var job := {
		"model": u.get("model", {}),
		"sounds": u.get("sounds", []),
		"icon": u.get("icon", {}),
	}
	var f := FileAccess.open(job_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(job))
	f.close()
	_show_model_overlay("正在提取 %s…" % str(u.get("name", "")))
	_model_status.text = "正在提取模型与贴图…"
	_extract_started = Time.get_ticks_msec() / 1000.0
	_extract_pid = OS.create_process(_helper_node, PackedStringArray([
		_helper_js, "extract-unit", _storage_path, job_path, _extract_dir,
	]))
	if _extract_pid <= 0:
		_extract_pid = -1
		_show_model_overlay("无法启动抽取助手")


func _safe(s: String) -> String:
	var out := ""
	for i in s.length():
		var ch := s[i]
		if ch == "/" or ch == "\\" or ch == ":" or ch == "*" or ch == "?" or ch == "\"" or ch == "<" or ch == ">" or ch == "|":
			out += "_"
		else:
			out += ch
	return out


func _show_model_overlay(text: String) -> void:
	_model_overlay_label.text = text
	_model_overlay_label.visible = text != ""


func _process(delta: float) -> void:
	_update_uv_scroll(delta)
	if _extract_pid != -1:
		if not OS.is_process_running(_extract_pid):
			var pid := _extract_pid
			_extract_pid = -1
			if FileAccess.file_exists(_extract_dir.path_join("result.json")):
				_load_model_result(_extract_dir)
			else:
				_show_model_overlay("抽取失败：没有生成结果")
			if not _extract_queue.is_empty():
				var q = _extract_queue.pop_front()
				_extract_queue.clear()
				_start_extract(q[0], q[1])
	if _portrait_pid != -1 and not OS.is_process_running(_portrait_pid):
		_on_portrait_done()
	if _scan_pid != -1:
		if _scan_progress_file != "" and FileAccess.file_exists(_scan_progress_file):
			var txt := FileAccess.get_file_as_string(_scan_progress_file)
			var lines := txt.split("\n", false)
			if not lines.is_empty():
				_show_model_overlay("正在扫描 GameData…\n" + lines[lines.size() - 1])
		if not OS.is_process_running(_scan_pid):
			var done_stage := _scan_stage
			_scan_pid = -1
			if done_stage == "catalog":
				_start_icon_build()
			else:
				_finish_scan()


func _load_model_result(dir: String) -> void:
	if not _preview_mode and str(_extract_unit.get("id", "")) != _current_key:
		return
	var rtxt := FileAccess.get_file_as_string(dir.path_join("result.json"))
	var res = JSON.parse_string(rtxt)
	if not (res is Dictionary) or not res.get("ok", false):
		var msg := "模型抽取失败"
		if res is Dictionary:
			msg += ": " + str(res.get("error", ""))
		_show_model_overlay(msg)
		return
	_loaded_model_data = _extract_unit.get("model", {}) if _extract_unit.get("model", null) is Dictionary else {}
	var glb := str(res.get("glb", dir.path_join("model.glb")))
	if not FileAccess.file_exists(glb):
		_show_model_overlay("glb 文件不存在")
		return
	_load_glb(glb, dir, res)
	if not _preview_mode:
		_apply_extracted_sounds(res)
	if _no_mesh_model:
		_show_model_overlay("该模型只包含粒子发射器/灯光，暂不支持预览")
	else:
		_show_model_overlay("")


func _load_glb(glb_path: String, dir: String, res: Dictionary) -> void:
	for child in _model_root.get_children():
		child.queue_free()
	_anim_player = null
	_no_mesh_model = false
	_team_materials.clear()
	_scroll_mats.clear()
	_uv_scroll = {}
	_anim_playing_name = ""
	_cmd_playlist.clear()
	_cmd_playlist_index = 0

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(glb_path, state)
	if err != OK:
		_show_model_overlay("glb 加载失败 (%d)" % err)
		return
	var scene := doc.generate_scene(state)
	if scene == null:
		_show_model_overlay("glb 场景生成失败")
		return
	_model_root.add_child(scene)
	var has_mesh := false
	for m in scene.find_children("*", "MeshInstance3D", true, false):
		if (m as MeshInstance3D).mesh != null:
			has_mesh = true
			break
	if not has_mesh:
		# 纯粒子/灯光特效（如攻城坦克的命中特效）在 glb 里没有网格，无法预览
		_populate_animations()
		var nm := _preview_name if _preview_mode else str(_current_unit.get("name", ""))
		_no_mesh_model = true
		_model_status.text = "%s · 仅粒子特效" % nm
		return
	_place_model(scene)

	var aps := scene.find_children("*", "AnimationPlayer", true, false)
	if not aps.is_empty():
		_anim_player = aps[0]
		if not _anim_player.animation_finished.is_connected(_on_anim_finished):
			_anim_player.animation_finished.connect(_on_anim_finished)
	_apply_team_materials(scene, dir, res)
	_fit_camera(scene)
	_populate_animations()
	_apply_anim_durations()
	if _preview_mode and _preview_anim != "" and str(_extract_unit.get("id", "")).begins_with("preview_"):
		_anim_loop.button_pressed = false
		var want := _resolve_anim_name(_preview_anim)
		if want != "":
			for i in _anim_select.item_count:
				if _anim_select.get_item_text(i) == want:
					_anim_select.select(i)
					break
			_play_anim_name(want)
	var shown_name := _preview_name if _preview_mode else str(_current_unit.get("name", ""))
	_model_status.text = "%s · %d 个动画" % [shown_name, _anim_select.item_count if _anim_select else 0]


func _apply_team_materials(root: Node, dir: String, res: Dictionary) -> void:
	_apply_model_materials(root, dir, res, _team_materials, _scroll_mats, true)


func _apply_portrait_materials(root: Node, dir: String, res: Dictionary) -> void:
	# 肖像带镜头光晕/胸灯面片，M3 的发光倍率按 4 倍加色会整片过曝
	_apply_model_materials(root, dir, res, _portrait_team_materials, [], false, 1.0)


func _apply_model_materials(root: Node, dir: String, res: Dictionary, team_out: Array, scroll_out: Array, track_scroll: bool, fx_max: float = 4.0) -> void:
	var shader := load("res://shaders/teamcolor.gdshader")
	var fx_add_shader := load("res://shaders/effect_add.gdshader")
	var fx_alpha_shader := load("res://shaders/effect_alpha.gdshader")
	var overrides: Dictionary = res.get("textures", {})
	var albedo_tex: Texture2D = _load_optional_texture(dir.path_join("textures").path_join(str(overrides.get("albedo", ""))))
	var normal_tex: Texture2D = _load_optional_texture(dir.path_join("textures").path_join(str(overrides.get("normal", ""))))
	var emissive_tex: Texture2D = _load_optional_texture(dir.path_join("textures").path_join(str(overrides.get("emissive", ""))))
	var mat_info: Dictionary = res.get("materials", {}) if res.get("materials", null) is Dictionary else {}
	var base_albedo := str(res.get("baseAlbedo", "")).to_lower()
	var scroll_info: Dictionary = res.get("uvScroll", {}) if res.get("uvScroll", null) is Dictionary else {}
	if track_scroll:
		_uv_scroll = scroll_info
	# 有 UV 滚动轨道的材质名集合（如坦克履带 material_0 / material_2）
	var scroll_names := {}
	for anim_name in scroll_info:
		if scroll_info[anim_name] is Dictionary:
			for mn in scroll_info[anim_name]:
				scroll_names[str(mn)] = true

	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var src: Material = mi.mesh.surface_get_material(si)
			if src == null and mi.get_surface_override_material(si) != null:
				src = mi.get_surface_override_material(si)
			var mat := ShaderMaterial.new()
			mat.shader = shader
			var at: Texture2D = albedo_tex
			var nt: Texture2D = normal_tex
			var et: Texture2D = emissive_tex
			var albedo_color := Color.WHITE
			var roughness := 0.75
			var metallic := 0.0
			var mat_name := ""
			if src is BaseMaterial3D:
				var b := src as BaseMaterial3D
				mat_name = b.resource_name
				if at == null:
					at = b.albedo_texture
				if nt == null and b.normal_enabled:
					nt = b.normal_texture
				if et == null:
					et = b.emission_texture
				albedo_color = b.albedo_color
				roughness = b.roughness
				metallic = b.metallic
			elif src != null:
				mat_name = src.resource_name
			# M3 解析失败（部分虫族肖像含新版数据块）时没有材质信息：
			# 不启用队伍色，避免整块模型被染成纯队伍色。
			var allow_team := false
			var blend := 0
			var fx_strength := 1.0
			var minfo = mat_info.get(mat_name, null)
			if minfo is Dictionary and bool(minfo.get("hide", false)):
				# 护盾外壳等常驻叠层（壁垒卫士的六边形护盾网格）：游戏里只在护盾
				# 激活/受击时点亮，静态展示时隐藏整个表面。
				mi.set_surface_override_material(si, _transparent_material())
				continue
			if minfo is Dictionary:
				allow_team = bool(minfo.get("teamColor", true))
				blend = int(minfo.get("blend", 0))
				fx_strength = clampf(float(minfo.get("emissive", 1.0)), 0.2, fx_max)
				# 没有漫反射贴图的实体材质（如头盔面罩的反射层 refmarine）不是颜色
				# 贴图驱动的部件，不参与队伍色染色，否则会被整块染成纯队伍色。
				var mat_diffuse := str(minfo.get("diffuse", "")).to_lower()
				if mat_diffuse == "" and blend == 0:
					allow_team = false
				# 全局基础贴图只覆盖原本就用它的材质；肖像里独立的背景/道具
				# 材质（如攻城坦克肖像的 *_bg_diff 背景）仍用 glb 自带的贴图，
				# 否则背景会错采角色 UV，画面出现一堆重叠的人脸/肢体。
				if base_albedo != "" and mat_diffuse != base_albedo and src is BaseMaterial3D:
					var own := src as BaseMaterial3D
					at = own.albedo_texture
					nt = own.normal_texture if own.normal_enabled else null
			# 特效材质（发射/命中/烟雾等）：M3 里是加色或 alpha 混合的自发光贴图，
			# 不能套用受光照、写深度的队伍色材质。
			if blend != 0:
				# 特效面片优先用 glb 材质自带的发光/底色贴图：选定了全局基础贴图
				# 的模型（如动态肖像）不能拿整张漫反射图去做加色，会整层过曝。
				var fx_tex: Texture2D = null
				if src is BaseMaterial3D:
					var sb := src as BaseMaterial3D
					fx_tex = sb.emission_texture if sb.emission_texture != null else sb.albedo_texture
				if fx_tex == null:
					fx_tex = et if et != null else at
				if fx_tex == null:
					# 没有贴图的纯色特效面片（玻璃/能量/光晕等）：套用 hint_default_white
					# 的着色器会整片纯白（火蝠、不朽者、折跃棱镜等头像被白块盖住）。
					# 加色/正片类别用 glb 材质里的颜色做无光照纯色面片；alpha 混合的
					# 无贴图面片通常是贴在镜头前的遮罩/光斑（火蝠面前的面片），隐藏。
					var add_solid := blend == 2 or blend == 3
					var flat_col := Color(0, 0, 0, 0)
					if src is BaseMaterial3D:
						var sb2 := src as BaseMaterial3D
						flat_col = sb2.albedo_color
						if flat_col.r + flat_col.g + flat_col.b < 0.004 and sb2.emission_enabled:
							flat_col = Color(sb2.emission.r, sb2.emission.g, sb2.emission.b, flat_col.a)
					if add_solid and flat_col.r + flat_col.g + flat_col.b >= 0.004:
						var flat := StandardMaterial3D.new()
						flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
						flat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						flat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
						flat.cull_mode = BaseMaterial3D.CULL_DISABLED
						flat.disable_receive_shadows = true
						flat.albedo_color = Color(flat_col.r, flat_col.g, flat_col.b, 1.0)
						mi.set_surface_override_material(si, flat)
					else:
						mi.set_surface_override_material(si, _transparent_material())
					continue
				var fx := ShaderMaterial.new()
				fx.shader = fx_add_shader if (blend == 2 or blend == 3) else fx_alpha_shader
				fx.set_shader_parameter("tex", fx_tex)
				fx.set_shader_parameter("strength", fx_strength)
				fx.set_shader_parameter("uv_scroll", Vector2.ZERO)
				mi.set_surface_override_material(si, fx)
				if scroll_names.has(mat_name):
					scroll_out.append({"mat": fx, "name": mat_name, "offset": Vector2.ZERO})
				continue
			if at == null:
				# 无贴图的实体材质（纯色/发光部件，如不朽者眼部）：保留 glb 材质的颜色与
				# 发光色，不能交给 hint_default_white 的队伍色着色器渲染成白色。
				if src is BaseMaterial3D:
					continue
				mi.set_surface_override_material(si, _transparent_material())
				continue
			mat.set_shader_parameter("albedo_tex", at)
			mat.set_shader_parameter("normal_tex", nt)
			mat.set_shader_parameter("emissive_tex", et)
			mat.set_shader_parameter("albedo_color", albedo_color)
			mat.set_shader_parameter("has_normal", nt != null and not _debug_no_normal)
			mat.set_shader_parameter("has_emissive", et != null and not _debug_no_emissive)
			mat.set_shader_parameter("normal_strength", 1.0)
			mat.set_shader_parameter("emissive_strength", 1.0)
			mat.set_shader_parameter("roughness_value", roughness)
			mat.set_shader_parameter("metallic_value", metallic)
			mat.set_shader_parameter("team_color", _team_color())
			mat.set_shader_parameter("use_team_color", _team_enabled and allow_team and not _debug_no_team)
			mat.set_shader_parameter("team_strength", 1.0)
			mat.set_shader_parameter("uv_scroll", Vector2.ZERO)
			mi.set_surface_override_material(si, mat)
			team_out.append({"mat": mat, "team": allow_team})
			if scroll_names.has(mat_name):
				scroll_out.append({"mat": mat, "name": mat_name, "offset": Vector2.ZERO})


# ---------------------------------------------------------------- 动态头像

func _transparent_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0, 0, 0, 0)
	return m

func _setup_portrait_world() -> void:
	var world = _portrait_viewport.world_3d
	if world == null:
		world = World3D.new()
		_portrait_viewport.world_3d = world
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0a0f16")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#a9bdd6")
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.75
	world.environment = env
	_portrait_stage = Node3D.new()
	_portrait_viewport.add_child(_portrait_stage)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-30, -35, 0)
	key.light_color = Color("#e6ecff")
	key.light_energy = 0.75
	_portrait_stage.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-8, 160, 0)
	rim.light_color = Color("#6fa8ff")
	rim.light_energy = 0.4
	_portrait_stage.add_child(rim)
	_portrait_camera = Camera3D.new()
	_portrait_camera.fov = 26.0
	_portrait_camera.near = 0.02
	_portrait_camera.far = 100.0
	_portrait_stage.add_child(_portrait_camera)
	_portrait_camera.current = true
	_portrait_model_root = Node3D.new()
	_portrait_stage.add_child(_portrait_model_root)


func _portrait_key_for(u: Dictionary) -> String:
	return "%s_v%d_%s_portrait_cam4" % [str(_catalog_build), CACHE_VERSION, _safe(str(u.get("id", "")))]


func _portrait_set_message(text: String) -> void:
	if _portrait_label:
		_portrait_label.text = text
		_portrait_label.visible = text != ""


func _clear_portrait_model() -> void:
	if _portrait_model_root != null:
		for c in _portrait_model_root.get_children():
			c.queue_free()
	_portrait_player = null
	_portrait_loaded_key = ""
	_portrait_team_materials.clear()


func _clear_portrait() -> void:
	_clear_portrait_model()
	_portrait_key = ""
	_portrait_set_message("")


func _show_portrait(u: Dictionary) -> void:
	if _portrait_panel == null:
		return
	var model: Dictionary = u.get("model", {}) if u.get("model", null) is Dictionary else {}
	var portrait: Dictionary = model.get("portrait", {}) if model.get("portrait", null) is Dictionary else {}
	var pm3 := str(portrait.get("m3", "")).to_lower()
	# 旧目录里仍可能带着转场特效/剧情背景板模型：它们不是真正的肖像，按无头像处理。
	if pm3 == "" or pm3.find("portraittransition") >= 0 or pm3.find("background_portrait") >= 0 or pm3.find("portraitbackground") >= 0:
		_portrait_panel.visible = false
		_clear_portrait()
		return
	_portrait_panel.visible = true
	var key := _portrait_key_for(u)
	if key == _portrait_loaded_key and _portrait_player != null:
		return
	if _portrait_pid != -1:
		_portrait_pending = [[key, u, portrait]]
		return
	_portrait_start(key, u, portrait)


func _portrait_start(key: String, u: Dictionary, portrait: Dictionary) -> void:
	_portrait_key = key
	_portrait_dir = _cache_dir.path_join("units").path_join(_safe(key))
	_portrait_durs = portrait.get("animDurations", {}) if portrait.get("animDurations", null) is Dictionary else {}
	DirAccess.make_dir_recursive_absolute(_portrait_dir)
	if FileAccess.file_exists(_portrait_dir.path_join("model.glb")) and FileAccess.file_exists(_portrait_dir.path_join("result.json")):
		_load_portrait(_portrait_dir)
		return
	if _storage_path == "":
		_portrait_set_message("未找到客户端，无法提取头像")
		return
	var job_path := _portrait_dir.path_join("job.json")
	var job := {"model": portrait, "sounds": [], "icon": {}}
	var f := FileAccess.open(job_path, FileAccess.WRITE)
	if f == null:
		_portrait_set_message("无法写入头像任务")
		return
	f.store_string(JSON.stringify(job))
	f.close()
	_clear_portrait_model()
	_portrait_set_message("正在提取头像…")
	_portrait_pid = OS.create_process(_helper_node, PackedStringArray([
		_helper_js, "extract-unit", _storage_path, job_path, _portrait_dir,
	]))
	if _portrait_pid <= 0:
		_portrait_pid = -1
		_portrait_set_message("无法启动头像提取")


func _on_portrait_done() -> void:
	_portrait_pid = -1
	if _portrait_key == _portrait_key_for(_current_unit):
		_load_portrait(_portrait_dir)
	if not _portrait_pending.is_empty():
		var p = _portrait_pending.pop_front()
		_portrait_pending.clear()
		if str(p[0]) == _portrait_key_for(_current_unit):
			_portrait_start(str(p[0]), p[1], p[2])
		elif not _current_unit.is_empty():
			_show_portrait(_current_unit)


func _load_portrait(dir: String) -> void:
	_clear_portrait_model()
	var rtxt := FileAccess.get_file_as_string(dir.path_join("result.json"))
	var res = JSON.parse_string(rtxt)
	if not (res is Dictionary) or not res.get("ok", false):
		_portrait_set_message("头像提取失败")
		return
	var glb := str(res.get("glb", dir.path_join("model.glb")))
	if not FileAccess.file_exists(glb):
		_portrait_set_message("头像模型不存在")
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(glb, state) != OK:
		_portrait_set_message("头像加载失败")
		return
	var scene := doc.generate_scene(state)
	if scene == null:
		_portrait_set_message("头像场景生成失败")
		return
	# 有些肖像 m3 只是场景占位（如阿蒙的 AmonEx2Portrait），不含任何网格：
	# 与其显示一个空黑框，不如当作没有头像隐藏头像框。
	var has_mesh := false
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var pm := node as MeshInstance3D
		if pm.mesh != null and pm.mesh.get_surface_count() > 0:
			has_mesh = true
			break
	if not has_mesh:
		scene.free()
		_portrait_panel.visible = false
		_portrait_set_message("")
		return
	_portrait_model_root.add_child(scene)
	_apply_portrait_materials(scene, dir, res)
	_portrait_player = null
	for ap in scene.find_children("*", "AnimationPlayer", true, false):
		_portrait_player = ap
		break
	if _portrait_player != null:
		if not _portrait_durs.is_empty():
			for nm in _portrait_player.get_animation_list():
				var base := str(nm)
				if base.ends_with("_full"):
					base = base.substr(0, base.length() - 5)
				var sec = _portrait_durs.get(base, _portrait_durs.get(str(nm), null))
				if sec == null or float(sec) <= 0.01:
					continue
				var anim := _portrait_player.get_animation(str(nm))
				if anim:
					anim.length = float(sec)
		var names := _portrait_player.get_animation_list()
		var idle := ""
		for cand in ["stand_full", "stand", "idle", "talk"]:
			for nm in names:
				if str(nm).to_lower() == cand:
					idle = str(nm)
					break
			if idle != "":
				break
		if idle == "":
			for nm in names:
				if str(nm).to_lower().begins_with("stand"):
					idle = str(nm)
					break
		if idle == "" and names.size() > 0:
			idle = str(names[0])
		if idle != "":
			var anim := _portrait_player.get_animation(idle)
			if anim:
				anim.loop_mode = Animation.LOOP_LINEAR
			_portrait_player.play(idle)
	_frame_portrait(scene, res.get("camera", null))
	_portrait_loaded_key = _portrait_key
	_portrait_set_message("")


## 肖像模型常附带一块队伍色大背板（只有几个三角形、跨度比头部大得多），
## 按三角面数占比过滤掉这类离群面片，返回主体包围盒与被排除的面片列表。
func _portrait_bounds(scene: Node) -> Dictionary:
	var surfaces: Array = []
	var total_tris := 0
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := mi.global_transform
		for si in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if verts.is_empty():
				continue
			var idx = arrays[Mesh.ARRAY_INDEX]
			var tris: int = (idx.size() if idx != null and idx.size() > 0 else verts.size()) / 3
			var box := AABB(xf * verts[0], Vector3.ZERO)
			for v in verts:
				box = box.expand(xf * v)
			surfaces.append({"box": box, "tris": tris, "diag": box.size.length(), "mi": mi, "si": si})
			total_tris += tris
	if surfaces.is_empty():
		return {"has": false, "box": AABB(), "ignored": []}
	var core_box := AABB()
	var has_core := false
	for s in surfaces:
		if s.tris * 33 >= total_tris:
			core_box = s.box if not has_core else core_box.merge(s.box)
			has_core = true
	var core_diag: float = core_box.size.length() if has_core else 0.0
	var box := AABB()
	var has := false
	var ignored: Array = []
	for s in surfaces:
		if has_core and s.tris * 10 < total_tris and s.diag > core_diag * 1.5:
			ignored.append(s)
			continue
		box = s.box if not has else box.merge(s.box)
		has = true
	return {"has": has, "box": box, "ignored": ignored}


func _frame_portrait(scene: Node, camera_info: Variant) -> void:
	if _portrait_camera == null:
		return
	var bounds := _portrait_bounds(scene)
	if not bounds.has:
		return
	var box: AABB = bounds.box
	for s in bounds.ignored:
		var mi: MeshInstance3D = s.mi
		var hide := StandardMaterial3D.new()
		hide.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hide.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hide.albedo_color = Color(0, 0, 0, 0)
		mi.set_surface_override_material(s.si, hide)
	var target := box.get_center()
	var zoom := maxf(_debug_portrait_zoom, 0.1)
	var used_m3_cam := false
	var cinfo: Dictionary = camera_info if camera_info is Dictionary else {}
	var cpos = cinfo.get("pos", null)
	if cpos is Array and cpos.size() == 3:
		# 肖像 M3 自带游戏内相机（CameraPortrait 骨骼）：直接采用其机位与视野，
		# 只把目标点对准主体包围盒中心。
		var p := Vector3(float(cpos[0]), float(cpos[1]), float(cpos[2]))
		var diag := box.size.length()
		var pd := p.distance_to(target)
		if diag > 0.0 and pd > diag * 0.2 and pd < diag * 30.0:
			var fov_deg := float(cinfo.get("fov", 0.0)) * 180.0 / PI
			if fov_deg < 3.0 or fov_deg > 120.0:
				fov_deg = 26.0
			_portrait_camera.fov = clampf(fov_deg * zoom, 2.0, 150.0)
			_portrait_camera.global_position = p
			var fwd_v = cinfo.get("fwd", null)
			if fwd_v is Array and fwd_v.size() == 3:
				# 相机朝向直接取肖像 M3 里相机骨骼的旋转（与游戏内肖像一致）
				var fwd := Vector3(float(fwd_v[0]), float(fwd_v[1]), float(fwd_v[2]))
				if fwd.length() > 0.1:
					var up := Vector3.UP
					var up_v = cinfo.get("up", null)
					if up_v is Array and up_v.size() == 3:
						var uv := Vector3(float(up_v[0]), float(up_v[1]), float(up_v[2]))
						if uv.length() > 0.1 and absf(uv.normalized().dot(fwd.normalized())) < 0.98:
							up = uv.normalized()
					_portrait_camera.look_at_from_position(p, p + fwd, up)
					used_m3_cam = true
			if not used_m3_cam:
				_portrait_camera.look_at(target, Vector3.UP)
				used_m3_cam = true
	if not used_m3_cam:
		_portrait_camera.fov = 26.0
		var half := maxf(box.size.y * 0.55, 0.06)
		var dist := clampf(half / tan(deg_to_rad(_portrait_camera.fov * 0.5)), 0.2, 50.0) * zoom
		var basis := Basis.from_euler(Vector3(deg_to_rad(-4.0), deg_to_rad(_debug_portrait_yaw), 0))
		_portrait_camera.global_position = target + basis * Vector3(0, 0, dist)
		_portrait_camera.look_at(target, Vector3.UP)


func _load_optional_texture(path: String) -> Texture2D:
	if path == "" or not FileAccess.file_exists(path):
		return null
	return _load_texture(path)


func _team_color() -> Color:
	var c: Array = TEAM_COLORS[clampi(_team_color_index, 0, TEAM_COLORS.size() - 1)]
	return Color8(c[0], c[1], c[2])


func _model_bounds(root: Node) -> Dictionary:
	var has := false
	var box := AABB()
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var aabb: AABB = mi.global_transform * mi.get_aabb()
		if not has:
			box = aabb
			has = true
		else:
			box = box.merge(aabb)
	return {"has": has, "box": box}


func _is_air_unit() -> bool:
	if _preview_mode:
		return false
	var stats = _extract_unit.get("stats", {})
	if not (stats is Dictionary):
		return false
	var planes: Array = stats.get("planes", [])
	return planes.has("Air") and not planes.has("Ground")


## 空中单位不贴地：把模型整体抬到地面上方一段距离，并在地面放一块柔和投影。
func _place_model(scene: Node3D) -> void:
	scene.position = Vector3.ZERO
	if _air_shadow != null:
		_air_shadow.visible = false
	if not _is_air_unit():
		return
	var bounds := _model_bounds(scene)
	if not bounds.has:
		return
	var box: AABB = bounds.box
	var gap := clampf(box.size.y * 0.55, 0.35, 1.8)
	scene.position.y = gap - box.position.y
	if _air_shadow != null:
		var c := box.get_center()
		_air_shadow.position = Vector3(c.x, 0.015, c.z)
		_air_shadow.scale = Vector3(maxf(box.size.x * 0.62, 0.5), 1.0, maxf(box.size.z * 0.62, 0.5))
		_air_shadow.visible = true


func _fit_camera(root: Node) -> void:
	var bounds := _model_bounds(root)
	if not bounds.has:
		return
	var box: AABB = bounds.box
	_target = box.get_center()
	_target.y = box.position.y + box.size.y * 0.45
	var size := maxf(maxf(box.size.x, box.size.y), box.size.z)
	_distance = maxf(size * 2.0, 0.8)
	_yaw = deg_to_rad(208.0)
	_pitch = deg_to_rad(-8.0)
	_update_camera()


func _apply_anim_durations() -> void:
	if _anim_player == null:
		return
	var durs: Dictionary = _loaded_model_data.get("animDurations", {})
	if durs.is_empty():
		return
	for name in _anim_player.get_animation_list():
		var key := str(name)
		var base := key
		if base.ends_with("_full"):
			base = base.substr(0, base.length() - 5)
		var sec = durs.get(base, durs.get(key, null))
		if sec == null or float(sec) <= 0.01:
			continue
		var anim := _anim_player.get_animation(key)
		if anim:
			anim.length = float(sec)
			if OS.get_cmdline_user_args().has("--dump-anims"):
				print("ANIM ", key, " -> ", anim.length)
	# The imported clips currently use the full M3 keyframe span (some are
	# 20–60 s). Trim them to the real sequence interval, then replay the
	# currently selected clip so the new length takes effect.
	if _anim_select.item_count > 0:
		_play_anim_name(_anim_select.get_item_text(_anim_select.selected))


func _populate_animations() -> void:
	_anim_select.clear()
	if _anim_player == null:
		_anim_controls.visible = false
		return
	var names := _anim_player.get_animation_list()
	for n in names:
		_anim_select.add_item(str(n))
	if _anim_select.item_count == 0:
		_anim_controls.visible = false
		return
	_anim_controls.visible = true
	var idle := _find_anim(["stand_full", "stand", "idle"])
	if idle == "":
		idle = str(names[0])
	var idx := -1
	for i in _anim_select.item_count:
		if _anim_select.get_item_text(i) == idle:
			idx = i
			break
	_anim_select.select(maxi(idx, 0))
	_play_anim_name(idle)
	_anim_play_btn.text = "暂停"


func _anim_names() -> Array:
	var out: Array = []
	if _anim_player != null:
		for n in _anim_player.get_animation_list():
			out.append(str(n))
	return out


func _select_anim_dropdown(name: String) -> void:
	if _anim_select == null:
		return
	for i in _anim_select.item_count:
		if _anim_select.get_item_text(i) == name:
			_anim_select.select(i)
			break


func _reset_uv_scroll() -> void:
	for s in _scroll_mats:
		s.offset = Vector2.ZERO
		s.mat.set_shader_parameter("uv_scroll", Vector2.ZERO)


func _update_uv_scroll(delta: float) -> void:
	if _scroll_mats.is_empty() or _uv_scroll.is_empty() or _anim_playing_name == "":
		return
	if _anim_player == null or not _anim_player.is_playing():
		return
	var per_mat = _uv_scroll.get(_anim_playing_name, null)
	if not (per_mat is Dictionary):
		return
	for s in _scroll_mats:
		var speed = per_mat.get(s.name, null)
		if speed == null or not (speed is Array) or speed.size() < 2:
			continue
		var off: Vector2 = s.offset + Vector2(float(speed[0]), float(speed[1])) * delta
		off.x = fposmod(off.x, 1.0)
		off.y = fposmod(off.y, 1.0)
		s.offset = off
		s.mat.set_shader_parameter("uv_scroll", off)


## 按名字找动画：先精确匹配，再按后缀/包含匹配。不同皮肤的变形模型前缀不同
## （原版叫 Morph Start_full，霍纳与汉的 Junker 皮肤叫 Stand Morph Start_full）。
func _resolve_anim_name(name: String) -> String:
	if _anim_player == null or name == "":
		return ""
	var names := _anim_player.get_animation_list()
	var low := name.to_lower()
	for n in names:
		if str(n).to_lower() == low:
			return str(n)
	for n in names:
		if str(n).to_lower().ends_with(low):
			return str(n)
	for n in names:
		if str(n).to_lower().find(low) >= 0:
			return str(n)
	return ""


func _find_anim(patterns: Array) -> String:
	if _anim_player == null:
		return ""
	var names := _anim_player.get_animation_list()
	# Prefer an exact (case-insensitive) match first, e.g. "Stand_full" over
	# "Build A Stand_full" which animates a building rising out of the ground.
	for p in patterns:
		for n in names:
			if str(n).to_lower() == str(p).to_lower():
				return str(n)
	for p in patterns:
		for n in names:
			if str(n).to_lower().find(str(p)) >= 0:
				return str(n)
	return ""


func _play_anim_clip(name: String, loop: bool) -> void:
	if _anim_player == null or name == "":
		return
	var anim := _anim_player.get_animation(name)
	if anim:
		anim.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	_anim_loop.button_pressed = loop
	_anim_player.play(name)
	_anim_player.speed_scale = float(_anim_speed.value)
	_anim_play_btn.text = "暂停"
	_anim_playing_name = name
	_reset_uv_scroll()


func _play_anim_name(name: String) -> void:
	if _anim_player == null or name == "":
		return
	_cmd_playlist.clear()
	_cmd_playlist_index = 0
	_play_anim_clip(name, _anim_loop.button_pressed)


## 连播序列（如攻击 → Attack 01 → Attack Superior …）播完一段后自动接下一段。
func _on_anim_finished(anim_name: String) -> void:
	if _cmd_playlist.size() <= 1:
		return
	if anim_name != _cmd_playlist[_cmd_playlist_index]:
		return
	_cmd_playlist_index = (_cmd_playlist_index + 1) % _cmd_playlist.size()
	_play_playlist_item()


func _play_playlist_item() -> void:
	if _anim_player == null or _cmd_playlist.is_empty():
		return
	var name := _cmd_playlist[_cmd_playlist_index]
	_select_anim_dropdown(name)
	_play_anim_clip(name, false)
	_status_label.text = "%s (%d/%d): %s" % [_cmd_anim_label, _cmd_playlist_index + 1, _cmd_playlist.size(), name]


func _on_anim_selected(index: int) -> void:
	_play_anim_name(_anim_select.get_item_text(index))


func _play_anim_category(label: String) -> void:
	var patterns: Array = ANIM_PATTERNS.get(label, [])
	var found := _find_anim(patterns)
	if found != "":
		for i in _anim_select.item_count:
			if _anim_select.get_item_text(i) == found:
				_anim_select.select(i)
				break
		_play_anim_name(found)
		return
	# 主模型没有死亡动画时（坦克、陆战队员等的死亡是独立模型），回退到死亡动画模型：
	# 先找普通死亡，再依次试其它死亡变体（烧死、酸液等）。
	if label == "死亡":
		var deaths: Array = _current_unit.get("deaths", []) if _current_unit.get("deaths", null) is Array else []
		for d in deaths:
			if not (d is Dictionary) or str(d.get("m3", "")) == "":
				continue
			var anim := str(d.get("previewAnim", "Death"))
			_preview_related_model(d, anim)
			return


func _toggle_anim_play() -> void:
	if _anim_player == null:
		return
	if _anim_player.is_playing():
		_anim_player.pause()
		_anim_play_btn.text = "播放"
	else:
		_anim_player.play()
		_anim_play_btn.text = "暂停"


func _on_anim_speed(v: float) -> void:
	_anim_speed_label.text = "%.2f×" % v
	if _anim_player:
		_anim_player.speed_scale = v


func _on_team_toggled(on: bool) -> void:
	_team_enabled = on
	_team_toggle.text = "开" if on else "关"
	for m in _team_materials:
		if m:
			m.mat.set_shader_parameter("use_team_color", on and bool(m.team))
	for m in _portrait_team_materials:
		if m:
			m.mat.set_shader_parameter("use_team_color", on and bool(m.team))


func _on_team_swatch(i: int) -> void:
	_team_color_index = i
	_team_enabled = true
	_team_toggle.set_pressed_no_signal(true)
	_update_team_swatch_selection()
	for m in _team_materials:
		if m:
			m.mat.set_shader_parameter("team_color", _team_color())
			m.mat.set_shader_parameter("use_team_color", bool(m.team))
	for m in _portrait_team_materials:
		if m:
			m.mat.set_shader_parameter("team_color", _team_color())
			m.mat.set_shader_parameter("use_team_color", bool(m.team))


func _update_team_swatch_selection() -> void:
	for i in _team_buttons.size():
		var b: Button = _team_buttons[i]
		var c: Array = TEAM_COLORS[i]
		var border := Color.WHITE if i == _team_color_index else Color(1, 1, 1, 0.18)
		b.add_theme_stylebox_override("normal", _flat(Color8(c[0], c[1], c[2]), border, 2 if i == _team_color_index else 1, 4))


# ---------------------------------------------------------------- sounds

func _update_sounds(u: Dictionary) -> void:
	_sound_events = u.get("sounds", [])
	for b in _sound_event_buttons.values():
		if is_instance_valid(b):
			if b.get_parent():
				b.get_parent().remove_child(b)
			b.queue_free()
	_sound_event_buttons.clear()
	for child in _sound_flow.get_children():
		child.queue_free()
	_sound_queue.clear()
	_sound_event_index = 0
	if _sound_events.is_empty():
		_sound_title.text = "（该单位没有可用的语音）"
		return
	var row := _sound_title.get_parent() as HBoxContainer
	for i in _sound_events.size():
		var ev: Dictionary = _sound_events[i]
		var b := Button.new()
		b.text = str(ev.get("label", ev.get("event", "")))
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size.x = 88
		b.pressed.connect(_set_sound_event.bind(i))
		row.add_child(b)
		row.move_child(b, 1 + i)
		_sound_event_buttons[i] = b
	_set_sound_event(0)


func _set_sound_event(i: int) -> void:
	_sound_event_index = i
	for k in _sound_event_buttons.keys():
		var b: Button = _sound_event_buttons[k]
		b.set_pressed_no_signal(k == i)
	for child in _sound_flow.get_children():
		child.queue_free()
	_sound_queue.clear()
	if _sound_events.is_empty():
		return
	var ev: Dictionary = _sound_events[i]
	_sound_title.text = " · %s (%d)" % [str(ev.get("label", "")), int(ev.get("files", ev.get("assets", [])).size())]
	var files: Array = ev.get("files", [])
	for f in files:
		var name := str(f)
		var b := Button.new()
		b.text = _pretty_sound(name)
		b.tooltip_text = name
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_play_sound_file.bind(name))
		_sound_flow.add_child(b)


func _pretty_sound(name: String) -> String:
	var n := name.get_basename()
	n = n.replace("_", " ")
	if n.length() > 26:
		n = n.substr(0, 26) + "…"
	return n


func _play_sound_file(name: String) -> void:
	var dir := _extract_dir.path_join("sounds").path_join(name)
	if not FileAccess.file_exists(dir):
		return
	var stream: AudioStream = null
	if dir.to_lower().ends_with(".ogg"):
		stream = AudioStreamOggVorbis.load_from_file(dir)
	elif dir.to_lower().ends_with(".wav"):
		stream = AudioStreamWAV.load_from_file(dir)
	if stream == null:
		return
	_audio_player.stream = stream
	_audio_player.play()


func _play_all_sounds() -> void:
	if _sound_events.is_empty():
		return
	var ev: Dictionary = _sound_events[_sound_event_index]
	_sound_queue = ev.get("files", []).duplicate()
	_play_next_sound()


func _play_next_sound() -> void:
	if _sound_queue.is_empty():
		return
	var n := str(_sound_queue.pop_front())
	_play_sound_file(n)


func _apply_extracted_sounds(res: Dictionary) -> void:
	var by_event := {}
	for ev in res.get("sounds", []):
		if ev is Dictionary:
			by_event[str(ev.get("event", ""))] = ev.get("files", [])
	for ev in _sound_events:
		var key := str(ev.get("event", ""))
		if by_event.has(key):
			ev["files"] = by_event[key]
	_set_sound_event(_sound_event_index)


func _on_sound_finished() -> void:
	_play_next_sound()


# ---------------------------------------------------------------- export / settings

func _open_export_dialog() -> void:
	if _current_unit.is_empty():
		return
	var dlg := FileDialog.new()
	dlg.theme = theme
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.title = "选择导出目录"
	dlg.dir_selected.connect(func(dir: String) -> void:
		_export_current(dir)
		dlg.queue_free()
	)
	add_child(dlg)
	dlg.popup_centered(Vector2i(800, 600))


func _export_current(dir: String) -> void:
	if _current_unit.is_empty():
		return
	var u := _current_unit
	# 导出文件夹以“单位 ID_中文名”命名，例如 Marine_陆战队员
	var id_text := str(u.get("id", "unit")).strip_edges()
	var name_text := str(u.get("name", "")).strip_edges()
	var folder := id_text
	if name_text != "" and name_text.to_lower() != id_text.to_lower():
		folder = id_text + "_" + name_text
	var sub := _safe(folder)
	var dest := dir.path_join(sub)
	DirAccess.make_dir_recursive_absolute(dest)
	var src_glb := _extract_dir.path_join("model.glb")
	if FileAccess.file_exists(src_glb):
		DirAccess.copy_absolute(src_glb, dest.path_join("model.glb"))
	var tex_dir := _extract_dir.path_join("textures")
	if DirAccess.dir_exists_absolute(tex_dir):
		DirAccess.make_dir_recursive_absolute(dest.path_join("textures"))
		for f in DirAccess.get_files_at(tex_dir):
			DirAccess.copy_absolute(tex_dir.path_join(f), dest.path_join("textures").path_join(f))
	var snd_dir := _extract_dir.path_join("sounds")
	if DirAccess.dir_exists_absolute(snd_dir):
		DirAccess.make_dir_recursive_absolute(dest.path_join("sounds"))
		for f in DirAccess.get_files_at(snd_dir):
			DirAccess.copy_absolute(snd_dir.path_join(f), dest.path_join("sounds").path_join(f))
	var icon := _extract_dir.path_join("icon.png")
	if FileAccess.file_exists(icon):
		DirAccess.copy_absolute(icon, dest.path_join("icon.png"))
	var lines := PackedStringArray()
	lines.append("星际2单位素材 — %s (%s)" % [str(u.get("name", "")), str(u.get("id", ""))])
	lines.append("种族: %s   类别: %s" % [str(u.get("raceLabel", "")), CATEGORY_LABEL.get(str(u.get("category", "")), "")])
	var st: Dictionary = u.get("stats", {})
	lines.append("生命: %d  护盾: %d  能量: %d  护甲: %d" % [int(st.get("life", 0)), int(st.get("shields", 0)), int(st.get("energy", 0)), int(st.get("lifeArmor", 0))])
	lines.append("素材来源: 本地星际2客户端 %s (build %s)" % [_storage_path, str(_catalog_build)])
	var f := FileAccess.open(dest.path_join("info.txt"), FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	_status_label.text = "已导出到 " + dest


func _clear_cache() -> void:
	var d := DirAccess.open(_cache_dir)
	if d:
		for sub in d.get_directories():
			_remove_dir_recursive(_cache_dir.path_join(sub))
	_status_label.text = "素材缓存已清空"


func _remove_dir_recursive(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for sub in d.get_directories():
		_remove_dir_recursive(path.path_join(sub))
	for f in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


func _start_catalog_rebuild() -> void:
	if _scan_pid != -1:
		return
	if _extract_pid != -1:
		_status_label.text = "正在提取素材，稍后再刷新目录"
		return
	if _storage_path == "":
		_status_label.text = "没有客户端目录，无法扫描"
		return
	if not FileAccess.file_exists(_helper_node):
		_status_label.text = "缺少抽取助手"
		return
	_scan_stage = "catalog"
	_scan_progress_file = _cache_dir.path_join("scan_progress.txt")
	DirAccess.make_dir_recursive_absolute(_cache_dir)
	var f := FileAccess.open(_scan_progress_file, FileAccess.WRITE)
	f.store_string("准备扫描…\n")
	f.close()
	_show_model_overlay("正在扫描 GameData…\n首次扫描约 30 秒")
	_scan_pid = OS.create_process(_helper_node, PackedStringArray([
		_helper_js, "build-catalog", _storage_path,
		_data_dir.path_join("catalog.json"), _scan_progress_file,
	]))
	if _scan_pid <= 0:
		_scan_pid = -1
		_show_model_overlay("无法启动扫描助手")


func _start_icon_build() -> void:
	_scan_stage = "icons"
	_show_model_overlay("正在提取单位图标…")
	_scan_pid = OS.create_process(_helper_node, PackedStringArray([
		_helper_js, "build-icons", _storage_path,
		_data_dir.path_join("catalog.json"), _data_dir.path_join("icons"),
	]))
	if _scan_pid <= 0:
		_scan_pid = -1
		_finish_scan()


func _finish_scan() -> void:
	_show_model_overlay("")
	_load_catalog()
	_catalog_build = int(_catalog.get("build", 0))
	_unit_icon_cache.clear()
	_texture_cache.clear()
	_update_status()
	_set_profile(_profile_id)
	if _current_key != "":
		_select_by_key(_current_key)
	elif _has_unit("Marine"):
		_select_by_key("Marine")
	elif _filtered.size() > 0:
		_select_unit(_filtered[0])
	_status_label.text = "GameData 目录已更新"


func _debug_do_transform() -> void:
	for pg in _current_unit.get("cards", []):
		for card in pg.get("buttons", []):
			if card is Dictionary and card.get("morph"):
				_on_card_clicked(card)
				return
	_status_label.text = "当前单位没有变形卡"


func _debug_do_related() -> void:
	for w in _current_unit.get("weapons", []):
		var models: Array = w.get("models", [])
		if not models.is_empty():
			_preview_related_model(models[clampi(_debug_related_index, 0, models.size() - 1)], "")
			return
	for a in _current_unit.get("abilities", []):
		var models: Array = a.get("models", [])
		if not models.is_empty():
			_preview_related_model(models[0], "")
			return
	_status_label.text = "当前单位没有可预览的武器/技能模型"


func _debug_capture(path: String) -> void:
	await get_tree().create_timer(1.0).timeout
	for i in 120:
		if _extract_pid == -1 and _extract_queue.is_empty() and _anim_player != null and _portrait_pid == -1:
			break
		await get_tree().create_timer(0.25).timeout
	await get_tree().create_timer(0.4).timeout
	if _debug_card != "" and _anim_player != null:
		var card := _debug_find_card(_debug_card)
		if not card.is_empty():
			_on_card_clicked(card)
		await get_tree().create_timer(_debug_anim_time if _debug_anim_time > 0.0 else 0.4).timeout
	elif _debug_anim != "" and _anim_player != null:
		for i in _anim_select.item_count:
			if _anim_select.get_item_text(i) == _debug_anim:
				_anim_select.select(i)
				break
		_play_anim_name(_debug_anim)
		if _debug_anim_time > 0.0:
			await get_tree().create_timer(_debug_anim_time).timeout
		else:
			await get_tree().create_timer(0.4).timeout
	else:
		await get_tree().create_timer(0.4).timeout
	if _debug_detail_scroll >= 0 and _detail_scroll != null:
		await get_tree().process_frame
		_detail_scroll.scroll_vertical = _debug_detail_scroll
		await get_tree().create_timer(0.2).timeout
	if _debug_export_dir != "":
		_export_current(_debug_export_dir)
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png(path)
	get_tree().quit()


func _debug_find_card(text: String) -> Dictionary:
	var want := text.to_lower()
	for pg in _card_pages:
		if not (pg is Dictionary):
			continue
		for c in pg.get("buttons", []):
			if not (c is Dictionary):
				continue
			var face := str(c.get("face", "")).to_lower()
			var nm := str(c.get("name", "")).to_lower()
			var cmd := str(c.get("cmd", "")).to_lower()
			if face == want or nm == want or (cmd != "" and cmd.begins_with(want)):
				return c
	return {}


func _debug_capture_old(path: String) -> void:
	await get_tree().create_timer(1.0).timeout
	for i in 30:
		if _extract_pid == -1 and _anim_player != null:
			break
		await get_tree().create_timer(0.25).timeout
	if _debug_play_sound and not _sound_events.is_empty():
		var ev: Dictionary = _sound_events[0]
		var files: Array = ev.get("files", [])
		if not files.is_empty():
			_play_sound_file(str(files[0]))
	if _debug_export_dir != "":
		_export_current(_debug_export_dir)
	await get_tree().create_timer(0.4).timeout
	if _debug_anim != "" and _anim_player != null:
		for i in _anim_select.item_count:
			if _anim_select.get_item_text(i) == _debug_anim:
				_anim_select.select(i)
				break
		_play_anim_name(_debug_anim)
		if _debug_anim_time > 0.0:
			await get_tree().create_timer(_debug_anim_time).timeout
		else:
			await get_tree().create_timer(0.4).timeout
	else:
		await get_tree().create_timer(0.4).timeout
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png(path)
	get_tree().quit()


func _apply_saved_window() -> void:
	var w := int(_settings.get_value("ui", "window_w", 1600))
	var h := int(_settings.get_value("ui", "window_h", 900))
	if w >= 900 and h >= 600:
		get_window().size = Vector2i(w, h)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_settings.set_value("ui", "window_w", get_window().size.x)
		_settings.set_value("ui", "window_h", get_window().size.y)
		_settings.set_value("ui", "team_color", _team_color_index)
		_settings.set_value("ui", "team_enabled", _team_enabled)
		_settings.save("user://settings.cfg")