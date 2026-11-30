class_name BasePage
extends Control
## One page of the base (HangarUI). Pages draw the squad in `hub.units` and
## call back into the hub to change it (hub.squad_changed()).

var hub: HangarUI
## Set when the squad changed while this page was hidden.
var dirty := true


## Builds the page's fixed frame (once).
func build() -> void:
	pass


## Called each time the page is shown; `opts` come from hub.go().
func open(_opts: Dictionary) -> void:
	refresh()
	dirty = false


## Redraws everything that depends on the squad.
func refresh() -> void:
	pass


## The nodes that fade in one after another when the page opens.
func stagger_nodes() -> Array:
	return []


func animate_in() -> void:
	UiKit.stagger_in(stagger_nodes(), 0.05, 0.04)


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
