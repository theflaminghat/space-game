class_name SidebarControl
extends HBoxContainer

@onready var research_tree: Control = $research_tree
@onready var evolution_tree: Control = $EvolutionTreeUI
@onready var statistics: Control = $StatisticsPage
@onready var timeline_panel: Control = $TimelinePanel
@onready var politics_page: Control = $PoliticsPage
@onready var planet_info_page: PanelContainer = $"../../PlanetInfoPage"
@onready var build_panel: PanelContainer = $"../../BuildPanel"
@onready var launch_panel: PanelContainer = $"../../LaunchPanel"

## Star map and automation panels are created in code (no scene node needed) and live
## beside the other full-area panels in this HBoxContainer.
var star_map: StarMapPanel = null
var galaxy_map: GalaxyMapPanel = null
var galaxy_debug: GalaxyDebugPanel = null
var automation_panel: AutomationPanel = null
## Where the player divides the civilisation's thinking between research and forecasting.
var compute_panel: ComputePanel = null
## Merged planet panel (info + build + population tabs), created and assigned by Game.
var planet_tabs: Control = null
## What this run has been remembered for.
var achievements_page: AchievementsPage = null
## The cloned "automation" sidebar button, hidden until Industrial AI is researched.
var automation_button: Button = null

func _ready() -> void:
	star_map = StarMapPanel.new()
	star_map.hide()
	# Fills the available panel area (right of the sidebar buttons), like the other panels.
	add_child(star_map)
	_add_cloned_button("star_map", "star map", _on_starmap_pressed)

	# The player's galaxy map: a flat hex grid of the statistical regions, always drawn.
	galaxy_map = GalaxyMapPanel.new()
	galaxy_map.hide()
	add_child(galaxy_map)
	_add_cloned_button("galaxy_map", "galaxy", _on_galaxy_map_pressed)

	# Debug view of the galaxy in true (linear) scale, reading the star map's generated data.
	galaxy_debug = GalaxyDebugPanel.new()
	galaxy_debug.source = star_map
	galaxy_debug.hide()
	add_child(galaxy_debug)
	_add_cloned_button("galaxy_debug", "galaxy 3d", _on_galaxy_debug_pressed)

	compute_panel = ComputePanel.new()
	compute_panel.hide()
	add_child(compute_panel)
	_add_cloned_button("compute_panel", "compute", _on_compute_pressed)

	achievements_page = AchievementsPage.new()
	achievements_page.hide()
	add_child(achievements_page)
	_add_cloned_button("achievements", "records", _on_achievements_pressed)

	automation_panel = AutomationPanel.new()
	automation_panel.hide()
	add_child(automation_panel)
	automation_button = _add_cloned_button("automation", "automation", _on_automation_pressed)
	# Hidden by default; Game reveals it via set_automation_locked() once Industrial AI lands.
	if automation_button:
		automation_button.hide()

## Clone an existing sidebar button so the new one inherits its theme/size, then
## repoint it at the given handler.  Returns the new button (or null).
func _add_cloned_button(node_name: String, label: String, handler: Callable) -> Button:
	var src := get_node_or_null("sidebar/research") as Button
	if src == null:
		return null
	var btn: Button = src.duplicate()
	btn.name = node_name
	btn.text = label
	for conn in btn.pressed.get_connections():
		btn.pressed.disconnect(conn["callable"])
	btn.pressed.connect(handler)
	get_node("sidebar").add_child(btn)
	return btn

## Show/hide the Automation button (and close the panel if it's locked while open).
func set_automation_locked(locked: bool) -> void:
	if automation_button:
		automation_button.visible = not locked
	if locked and automation_panel and automation_panel.visible:
		automation_panel.hide()

func hide_all() -> void:
	research_tree.hide()
	evolution_tree.hide()
	statistics.hide()
	timeline_panel.hide()
	politics_page.hide()
	# The planet info + build panels are now tabs of one wrapper (set by Game); hide the whole
	# thing rather than the individual tab pages (hiding those confuses the TabContainer).
	if planet_tabs:
		planet_tabs.hide()
	launch_panel.hide()
	if star_map:
		star_map.hide()
	if galaxy_map:
		galaxy_map.hide()
	if galaxy_debug:
		galaxy_debug.hide()
	if compute_panel:
		compute_panel.hide()
	if automation_panel:
		automation_panel.hide()
	if achievements_page:
		achievements_page.hide()


## Toggle a panel: if it's already open, close everything (return to the default view);
## otherwise hide the others and open it.  Returns true when the panel is now shown.
func _toggle_panel(panel: Control) -> bool:
	var was_visible: bool = panel != null and panel.visible
	hide_all()
	if was_visible:
		return false
	if panel:
		panel.show()
	return true


func _on_research_pressed() -> void:
	_toggle_panel(research_tree)


func _on_launches_pressed() -> void:
	if _toggle_panel(launch_panel):
		# Let Game set the date, default origin, and launch-infrastructure discounts.
		var game := get_tree().current_scene
		if game and game.has_method("refresh_launch_panel"):
			game.refresh_launch_panel()


func _on_evolution_pressed() -> void:
	_toggle_panel(evolution_tree)


func _on_statistics_pressed() -> void:
	_toggle_panel(statistics)


func _on_timeline_pressed() -> void:
	if _toggle_panel(timeline_panel):
		# The present marker is only pushed on a year tick while the panel is open, so on the way
		# in it is given the year now — paused, or straight after a load, it was still at 1945.
		var game := get_tree().current_scene
		if game and game.has_method("refresh_timeline_panel"):
			game.refresh_timeline_panel()


func _on_politics_pressed() -> void:
	_toggle_panel(politics_page)


## Open the star map outright, rather than toggling it.  Used when something else — a timeline
## card, a notification — is taking the player there: arriving at a panel that closed again
## because it happened to be open already is not what they asked for.
## Game refreshes the record on the way in, so an achievement earned while the page was shut
## is there when it opens.
signal achievements_opened

func _on_achievements_pressed() -> void:
	if _toggle_panel(achievements_page):
		achievements_opened.emit()


func show_star_map() -> void:
	hide_all()
	if star_map == null:
		return
	star_map.show()
	var game := get_tree().current_scene
	if game and game.has_method("refresh_star_map"):
		game.refresh_star_map()


func _on_compute_pressed() -> void:
	if _toggle_panel(compute_panel):
		var game := get_tree().current_scene
		if game and game.has_method("refresh_compute_panel"):
			game.refresh_compute_panel()


func _on_starmap_pressed() -> void:
	if _toggle_panel(star_map):
		var game := get_tree().current_scene
		if game and game.has_method("refresh_star_map"):
			game.refresh_star_map()


func _on_galaxy_map_pressed() -> void:
	if _toggle_panel(galaxy_map):
		galaxy_map.refresh()


func _on_galaxy_debug_pressed() -> void:
	if _toggle_panel(galaxy_debug):
		galaxy_debug.queue_redraw()


func _on_automation_pressed() -> void:
	if _toggle_panel(automation_panel):
		# Refresh dropdowns/stock context if Game wants to (e.g. available fuels).
		var game := get_tree().current_scene
		if game and game.has_method("refresh_automation_panel"):
			game.refresh_automation_panel()
