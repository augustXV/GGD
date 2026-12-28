extends RefCounted

# Physical shadow geometry is independent of the camera cutaway; no lamp should spill through it.
static func configure(light: OmniLight3D) -> void:
	light.shadow_enabled = true
	light.omni_shadow_mode = OmniLight3D.SHADOW_CUBE
	light.shadow_bias = 0.035
	light.shadow_normal_bias = 0.20