extends RefCounted

## Chrome flottant de la zone carte de session.
##
## Extrait de `map_workspace.gd` (V3, round 9) : construction des éléments
## superposés à la scène carte — boussole de sorties (zones voisines), aide des
## raccourcis (H), mini-carte (C), carte du monde (M), fondu noir de transition
## et titres de zone. Tous les nœuds sont créés une fois au `_ready` du panneau
## et référencés par la façade (`_host._exits_lbl`, `_host._minimap`, ...).
##
## Aucun changement d'UI : mêmes ancrages, mêmes tailles, mêmes textes, mêmes
## couleurs de thème (`ThemeColors.MAP_*`).

const WorldMapOverlayScript := preload("res://scripts/session/world_map_overlay.gd")


## Construit tout le chrome et l'attache à la scène carte (`_host.stage`) ou à la
## racine de l'arbre pour les superpositions plein écran.
func build(host) -> void:
	_build_exits(host)
	_build_help(host)
	_build_minimap(host)
	_build_world_map(host)
	_build_fade_and_titles(host)
	_connect_cleanup(host)


func _build_exits(host) -> void:
	var stage: Control = host.stage
	var exits_panel := PanelContainer.new()
	exits_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var exits_style := StyleBoxFlat.new()
	exits_style.bg_color = ThemeColors.MAP_PANEL_BG_SOFT
	exits_style.corner_radius_top_left = 7
	exits_style.corner_radius_top_right = 7
	exits_style.corner_radius_bottom_left = 7
	exits_style.corner_radius_bottom_right = 7
	exits_style.content_margin_left = 9
	exits_style.content_margin_right = 9
	exits_style.content_margin_top = 4
	exits_style.content_margin_bottom = 4
	exits_panel.add_theme_stylebox_override("panel", exits_style)
	exits_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	exits_panel.offset_left = 12
	exits_panel.offset_top = 8
	stage.add_child(exits_panel)
	var exits_box := VBoxContainer.new()
	exits_box.add_theme_constant_override("separation", 2)
	exits_panel.add_child(exits_box)
	host._exits_lbl = Label.new()
	host._exits_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host._exits_lbl.add_theme_font_size_override("font_size", 12)
	host._exits_lbl.add_theme_color_override("font_color", ThemeColors.MAP_TEXT_WARM)
	host._exits_lbl.add_theme_color_override("font_shadow_color", ThemeColors.MAP_SHADOW_STRONG)
	host._exits_lbl.add_theme_constant_override("shadow_offset_x", 1)
	host._exits_lbl.add_theme_constant_override("shadow_offset_y", 1)
	exits_box.add_child(host._exits_lbl)
	host._exits_btn_box = HBoxContainer.new()
	host._exits_btn_box.add_theme_constant_override("separation", 4)
	exits_box.add_child(host._exits_btn_box)


func _build_help(host) -> void:
	var stage: Control = host.stage
	# Aide des raccourcis de session (touche H), centrée et compacte.
	var help_center := CenterContainer.new()
	help_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(help_center)
	host._help_overlay = PanelContainer.new()
	var help_overlay: PanelContainer = host._help_overlay
	help_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	help_overlay.custom_minimum_size = Vector2(560, 560)
	var help_style := StyleBoxFlat.new()
	help_style.bg_color = ThemeColors.MAP_HELP_BG
	help_style.border_color = ThemeColors.MAP_GOLD_BORDER
	help_style.set_border_width_all(1)
	help_style.set_corner_radius_all(10)
	help_style.set_content_margin_all(16)
	help_overlay.add_theme_stylebox_override("panel", help_style)
	help_center.add_child(help_overlay)
	var help_col := VBoxContainer.new()
	help_col.add_theme_constant_override("separation", 6)
	help_overlay.add_child(help_col)
	var help_text := RichTextLabel.new()
	help_text.bbcode_enabled = true
	help_text.scroll_active = true
	help_text.fit_content = false
	help_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help_text.add_theme_font_size_override("normal_font_size", 13)
	help_text.add_theme_font_size_override("bold_font_size", 14)
	help_text.custom_minimum_size = Vector2(520, 470)
	help_text.text = """[center][b]Aide de session[/b][/center]

[b]Déplacements[/b]
• Outil [b]Pas[/b] (D) : clic sur une case = déplacer le personnage sélectionné.
• [b]Flèches[/b] : déplacer le personnage sélectionné d'une case.
• Glisser un pion vers un bord de carte change de zone.
• Sorties cliquables en haut à gauche (fondu vers la zone voisine).
• Boutons [b]Groupe[/b] (G) et [b]Monde[/b] (M) dans la barre.

[b]Carte du monde[/b]
• [b]M[/b] ouvre/ferme la carte du monde.
• Clic sur une zone découverte : voyage rapide.
• Survol : nom et taille de la zone.

[b]Caméra[/b]
• Molette ou [b]+ / −[/b] : zoom.
• [b]G[/b] : recentrer sur le groupe · [b]F[/b] : cadrer la carte.
• [b]1-9[/b] : changer de carte/zone.

[b]Divers[/b]
• [b]C[/b] : mini-carte (clic = recentrer la caméra).
• [b]N[/b] : afficher/masquer les noms des figurines.
• [b]H[/b] ou [b]Échap[/b] : fermer cette aide."""
	help_col.add_child(help_text)
	var help_close := Button.new()
	help_close.text = "Fermer (H)"
	help_close.custom_minimum_size = Vector2(0, 30)
	help_close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help_close.pressed.connect(func(): host._help_overlay.visible = false)
	help_col.add_child(help_close)
	help_overlay.visible = false


func _build_minimap(host) -> void:
	var stage: Control = host.stage
	# Mini-carte de la zone courante (coin bas-droit, touche C).
	var mini_layer := Control.new()
	mini_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mini_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(mini_layer)
	host._minimap_panel = PanelContainer.new()
	var minimap_panel: PanelContainer = host._minimap_panel
	var mini_style := StyleBoxFlat.new()
	mini_style.bg_color = ThemeColors.MAP_PANEL_BG_DEEP
	mini_style.border_color = ThemeColors.MAP_GOLD_BORDER_SOFT
	mini_style.set_border_width_all(1)
	mini_style.set_corner_radius_all(8)
	mini_style.set_content_margin_all(2)
	minimap_panel.add_theme_stylebox_override("panel", mini_style)
	minimap_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap_panel.offset_left = -230
	minimap_panel.offset_top = -196
	minimap_panel.offset_right = -10
	minimap_panel.offset_bottom = -10
	mini_layer.add_child(minimap_panel)
	host._minimap = SessionMinimap.new()
	var minimap: SessionMinimap = host._minimap
	minimap.custom_minimum_size = Vector2(216, 182)
	minimap.mouse_filter = Control.MOUSE_FILTER_STOP
	minimap.jump_requested.connect(func(grid: Vector2):
		host.stage.focus_grid_rect(Rect2(grid - Vector2(4.0, 3.0), Vector2(8.0, 6.0)), 1.5)
	)
	minimap_panel.add_child(minimap)


func _build_world_map(host) -> void:
	# Carte du monde de session (touche M) : superposée à toute la fenêtre.
	host._world_map = WorldMapOverlayScript.new()
	host.get_tree().root.add_child(host._world_map)
	host._world_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host._world_map.visible = false
	host._world_map.zone_selected.connect(host._on_world_zone_selected)


func _build_fade_and_titles(host) -> void:
	# Fondu noir de transition entre zones (façon Dofus).
	host._fade = ColorRect.new()
	host._fade.color = ThemeColors.MAP_FADE_CLEAR
	host._fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host._fade.visible = false
	host.get_tree().root.add_child(host._fade)
	host._fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Titre de zone affiché pendant le fondu (façon Dofus).
	host._zone_title_lbl = Label.new()
	host._zone_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host._zone_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	host._zone_title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	host._zone_title_lbl.add_theme_font_size_override("font_size", 46)
	host._zone_title_lbl.add_theme_color_override("font_color", ThemeColors.MAP_TEXT_ZONE_TITLE)
	host._zone_title_lbl.add_theme_color_override(
		"font_shadow_color", ThemeColors.MAP_SHADOW_DENSE)
	host._zone_title_lbl.add_theme_constant_override("shadow_offset_x", 2)
	host._zone_title_lbl.add_theme_constant_override("shadow_offset_y", 2)
	host._zone_title_lbl.modulate.a = 0.0
	host._zone_title_lbl.visible = false
	host.get_tree().root.add_child(host._zone_title_lbl)
	host._zone_title_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Sous-titre « nouvelle zone découverte » sous le nom (première visite).
	host._zone_new_lbl = Label.new()
	host._zone_new_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host._zone_new_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	host._zone_new_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	host._zone_new_lbl.add_theme_font_size_override("font_size", 20)
	host._zone_new_lbl.add_theme_color_override(
		"font_color", ThemeColors.MAP_TEXT_ZONE_NEW)
	host._zone_new_lbl.add_theme_color_override(
		"font_shadow_color", ThemeColors.MAP_SHADOW_DENSE)
	host._zone_new_lbl.add_theme_constant_override("shadow_offset_x", 2)
	host._zone_new_lbl.add_theme_constant_override("shadow_offset_y", 2)
	host._zone_new_lbl.modulate.a = 0.0
	host._zone_new_lbl.visible = false
	host.get_tree().root.add_child(host._zone_new_lbl)
	host._zone_new_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host._zone_new_lbl.offset_top = 58


## Libère les superpositions ajoutées à la racine quand la session se ferme.
func _connect_cleanup(host) -> void:
	host.tree_exiting.connect(func():
		for node in [host._world_map, host._fade, host._zone_title_lbl, host._zone_new_lbl]:
			if node != null and is_instance_valid(node):
				node.queue_free()
	)
