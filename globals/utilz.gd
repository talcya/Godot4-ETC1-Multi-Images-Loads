extends Node

#class_name PrettyPrinter

static func pprint(text: String, color: String = "pink", size: int = 16) -> void:
	#print_rich("[color=%s] [font_size = %d] %s [/font_size][/color]" % [color, size, text])
	print_rich("[color=%s] %s [/color]" % [color, text])
