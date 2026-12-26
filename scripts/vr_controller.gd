extends XRController3D

## Minimal VR controller handler with haptic pulse feedback on trigger press.

@export var pulse_frequency: float = 120.0
@export var pulse_amplitude: float = 0.35
@export var pulse_duration: float = 0.05


func _ready() -> void:
	button_pressed.connect(_on_button_pressed)


func _on_button_pressed(button_name: String) -> void:
	if button_name == "trigger_click" or button_name == "grip_click":
		trigger_haptic_pulse("haptic", pulse_frequency, pulse_amplitude, pulse_duration, 0.0)
