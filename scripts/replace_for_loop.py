import sys

path = 'D:/GodotGame/block-ships/scripts/inventory_ui.gd'
with open(path, 'r', encoding='utf-8') as f:
    content = f.read()

# Replace the exact old block with new block
old = """\t\tfor item_id in ITEM_DEFS.keys():\n\t\t\tif item_id == -1:\n\t\t\t\tcontinue\n\n\t\t\tvar cnt: int = _get_item_count(item_id)\n\t\t\tvar card_data := _create_slot_panel(Vector2(95, 86), false, -1)\n\t\t\tvar card := card_data["panel"] as DragSlotPanel\n\t\t\tvar card_style: StyleBoxFlat = card_data["style"]\n\t\t\tcard.item_id = item_id\n\n\t\t\tcard.mouse_entered.connect(func():\n\t\t\t\thovered_bag_item_id = item_id\n\t\t\t\tcard_style.border_color = Color(0.4, 0.85, 1.0)\n\t\t\t)\n\t\t\tcard.mouse_exited.connect(func():\n\t\t\t\tif hovered_bag_item_id == item_id:\n\t\t\t\thovered_bag_item_id = -1\n\t\t\t\tcard_style.border_color = Color(0.3, 0.35, 0.4)\n\t\t\t)\n\n\t\t\tvar icon: ColorRect = card.find_child("Icon", true, false)\n\t\t\tvar icon_tex: TextureRect = card.find_child("IconTex", true, false)\n\t\t\tif item_icons.has(item_id) and item_icons[item_id] != null:\n\t\t\t\ticon_tex.texture = item_icons[item_id]\n\t\t\t\ticon_tex.custom_minimum_size = Vector2(32, 32)\n\t\t\t\ticon_tex.size_flags_horizontal = Control.SIZE_SHRINK_CENTER\n\t\t\t\ticon_tex.size_flags_vertical = Control.SIZE_SHRINK_CENTER\n\t\t\t\ticon_tex.visible = true\n\t\t\t\ticon.visible = false\n\t\t\telse:\n\t\t\t\ticon_tex.visible = false\n\t\t\t\ticon.visible = true\n\t\t\t\ticon.color = ITEM_DEFS[item_id]["name"] + "\\n" + str(cnt)\n\n\t\t\tbag_grid.add_child(card)"""

new = """\t\tfor stable_id in items.keys():\n\t\t\tif stable_id == "":\n\t\t\t\tcontinue\n\n\t\t\tvar runtime_id := Items_db.get_runtime_id(stable_id)\n\t\t\tvar cnt: int = items[stable_id]\n\t\t\tvar card_data := _create_slot_panel(Vector2(95, 86), false, -1)\n\t\t\tvar card := card_data["panel"] as DragSlotPanel\n\t\t\tvar card_style: StyleBoxFlat = card_data["style"]\n\t\t\tcard.item_id = runtime_id\n\n\t\t\tcard.mouse_entered.connect(func():\n\t\t\t\thovered_bag_item_id = runtime_id\n\t\t\t\tcard_style.border_color = Color(0.4, 0.85, 1.0)\n\t\t\t)\n\t\t\tcard.mouse_exited.connect(func():\n\t\t\t\tif hovered_bag_item_id == runtime_id:\n\t\t\t\thovered_bag_item_id = -1\n\t\t\t\tcard_style.border_color = Color(0.3, 0.35, 0.4)\n\t\t\t)\n\n\t\t\tvar icon: ColorRect = card.find_child("Icon", true, false)\n\t\t\tvar icon_tex: TextureRect = card.find_child("IconTex", true, false)\n\t\t\tif item_icons.has(runtime_id) and item_icons[runtime_id] != null:\n\t\t\t\ticon_tex.texture = item_icons[runtime_id]\n\t\t\t\ticon_tex.custom_minimum_size = Vector2(32, 32)\n\t\t\t\ticon_tex.size_flags_horizontal = Control.SIZE_SHRINK_CENTER\n\t\t\t\ticon_tex.size_flags_vertical = Control.SIZE_SHRINK_CENTER\n\t\t\t\ticon_tex.visible = true\n\t\t\t\ticon.visible = false\n\t\t\telse:\n\t\t\t\ticon_tex.visible = false\n\t\t\t\ticon.visible = true\n\t\t\t\ticon.color = _get_item_color(stable_id)\n\n\t\t\tvar lbl: Label = card.find_child("Count", true, false)\n\t\t\tlbl.text = _get_item_name(stable_id) + "\\n" + str(cnt)\n\n\t\t\tbag_grid.add_child(card)"""

if old in content:
    content = content.replace(old, new, 1)
    print("Replaced bag grid block successfully")
else:
    print("Pattern not found")
    # Debug: find the exact pattern
    idx = content.find('for item_id in ITEM_DEFS.keys():')
    if idx >= 0:
        print("Found at index", idx)
        print(repr(content[idx:idx+200]))

with open(path, 'w', encoding='utf-8') as f:
    f.write(content)
