class_name MainApp
extends Node
## Root of scenes/main.tscn, the game's main scene (P3-5). Owns the player's settings and moves
## between the main menu, the settings screen and a battle: Start adds a battle scene, the result
## screen's main-menu button frees it again.

const BATTLE_SCENE := preload("res://scenes/battle.tscn")

var settings := GameSettings.new()

var _battle: BattleApp

@onready var _menu: MainMenu = $MainMenu
@onready var _settings_panel: SettingsPanel = $SettingsPanel


func _ready() -> void:
	_menu.start_requested.connect(start_battle)
	_menu.settings_requested.connect(func() -> void: _settings_panel.open(settings))


## The running battle, or null in the menu.
func battle() -> BattleApp:
	return _battle


func start_battle() -> void:
	if _battle != null:
		return
	_battle = BATTLE_SCENE.instantiate() as BattleApp
	_battle.settings = settings
	_battle.menu_requested.connect(back_to_menu)
	add_child(_battle)
	_menu.visible = false


func back_to_menu() -> void:
	if _battle == null:
		return
	_battle.queue_free()
	_battle = null
	_menu.visible = true
