// Map overlay: draws the 100 km grid and the 10 km hex outlines.
//
// A shader is a small program that runs on the graphics card once for every
// pixel on screen. Drawing tens of thousands of hex outlines one by one would
// be slow; here the graphics card works out, for each pixel, "am I on the edge
// of a hex?" all at once, so it costs almost nothing however many hexes show.
//
// The node using this shader covers the whole map, and the node sits at (0, 0),
// so VERTEX positions are map positions in km.
shader_type canvas_item;

// One pixel per hex, white where the hex is land (hex outlines show only on land).
uniform sampler2D hex_land : filter_nearest;
// Camera zoom: screen pixels per km. Used to keep lines 1 pixel wide.
uniform float zoom = 1.0;
// 0 hides the hex outlines, 1 shows them fully (they fade in as you zoom).
uniform float hex_alpha = 0.0;
// Distance between grid lines in km (100, or 500 when zoomed far out).
uniform float grid_step = 100.0;

// Same numbers as HexGrid in scripts/map/hex_grid.gd.
const float HEX_RADIUS = 5.773502691896258;   // 10 / sqrt(3)
const float HEX_WIDTH = 10.0;
const float ROW_SPACING = 8.660254037844386;  // 1.5 * HEX_RADIUS
const float HEX_INRADIUS = 5.0;               // centre to the middle of a side

varying vec2 world;  // this pixel's position on the map, in km

void vertex() {
	world = VERTEX;
}

void fragment() {
	float pixel_km = 1.0 / zoom;  // how many km one screen pixel covers

	// --- 100 km grid: how far is this pixel from the nearest grid line?
	vec2 to_line = abs(fract(world / grid_step + 0.5) - 0.5) * grid_step;
	float grid = 1.0 - smoothstep(0.0, pixel_km, min(to_line.x, to_line.y));
	float alpha = 0.12 * grid;

	// --- hex outlines (same rounding as HexGrid.hex_at)
	if (hex_alpha > 0.0) {
		float q = (sqrt(3.0) / 3.0 * world.x - world.y / 3.0) / HEX_RADIUS;
		float r = (2.0 / 3.0 * world.y) / HEX_RADIUS;
		float s = -q - r;
		float rq = round(q), rr = round(r), rs = round(s);
		float dq = abs(rq - q), dr = abs(rr - r), ds = abs(rs - s);
		if (dq > dr && dq > ds) { rq = -rr - rs; } else if (dr > ds) { rr = -rq - rs; }
		int row = int(rr);
		int col = int(rq) + (row - (row & 1)) / 2;
		if (row >= 0 && col >= 0 && row < 302 && col < 401
				&& texelFetch(hex_land, ivec2(col, row), 0).r > 0.5) {
			vec2 centre = vec2(HEX_WIDTH * (float(col) + 0.5 * float(row & 1)), ROW_SPACING * float(row));
			vec2 d = abs(world - centre);
			// Distance from this pixel to the hex's edge (0 on the edge).
			float to_edge = HEX_INRADIUS - max(d.x, d.x * 0.5 + d.y * 0.8660254);
			float hex_line = 1.0 - smoothstep(0.0, pixel_km, to_edge);
			alpha = max(alpha, 0.14 * hex_alpha * hex_line);
		}
	}

	COLOR = vec4(1.0, 1.0, 1.0, alpha);
}
