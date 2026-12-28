// Draws the pieces that UnitPainter (native/src/unit_painter.h) puts together:
// each is a part of the sheet of UnitSheet, in a colour. INSTANCE_CUSTOM says
// which part: its corner and its size on the sheet. A dashed line has 9 in the
// last number, and in the third how many dashes there are.
//
// The colours on the sheet are already multiplied by how solid they are, which
// keeps the edges clean when the pictures are drawn smaller.
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

varying flat float dashes;
varying float along;
varying vec4 tint;

void vertex() {
	tint = vec4(COLOR.rgb * COLOR.a, COLOR.a);
	along = 0.0;
	dashes = 0.0;
	if (INSTANCE_CUSTOM.w > 8.0) {
		dashes = 1.0;
		along = UV.x * INSTANCE_CUSTOM.z;
		UV = INSTANCE_CUSTOM.xy;
	} else {
		UV = INSTANCE_CUSTOM.xy + UV * INSTANCE_CUSTOM.zw;
	}
}

void fragment() {
	COLOR = texture(TEXTURE, UV) * tint;
	if (dashes > 0.5) {
		COLOR *= step(fract(along), 0.5);
	}
}
