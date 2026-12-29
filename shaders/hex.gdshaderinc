// Hex grid helpers shared by the map shaders. Same maths as
// scripts/map/hex_grid.gd: pointy-top hexes, odd rows shifted right.
// A hex is named by its (column, row); "world" positions are in km.

// The size of the map, set by scripts/map/map_plan.gd.
global uniform vec2 map_km;
global uniform ivec2 hex_grid;  // columns and rows
global uniform float hex_km;    // from the middle of a hex to the next

#define MAP_KM map_km
#define HEX_COLS hex_grid.x
#define HEX_ROWS hex_grid.y
#define HEX_WIDTH hex_km
#define HEX_RADIUS (hex_km * 0.5773502691896258)   // centre to a corner
#define ROW_SPACING (hex_km * 0.8660254037844386)  // from row to row
#define HEX_INRADIUS (hex_km * 0.5)                // centre to the middle of a side

// The hex (column, row) that contains a point.
ivec2 hex_cell(vec2 world) {
	float q = (sqrt(3.0) / 3.0 * world.x - world.y / 3.0) / HEX_RADIUS;
	float r = (2.0 / 3.0 * world.y) / HEX_RADIUS;
	float s = -q - r;
	float rq = round(q), rr = round(r), rs = round(s);
	float dq = abs(rq - q), dr = abs(rr - r), ds = abs(rs - s);
	if (dq > dr && dq > ds) { rq = -rr - rs; } else if (dr > ds) { rr = -rq - rs; }
	int row = int(rr);
	return ivec2(int(rq) + (row - (row & 1)) / 2, row);
}

bool hex_on_map(ivec2 cell) {
	return cell.y >= 0 && cell.y < HEX_ROWS;
}

// The world wraps around east to west: the same hex with its column in range,
// for looking it up in a one-pixel-per-hex picture.
ivec2 hex_wrap(ivec2 cell) {
	return ivec2((cell.x + HEX_COLS) % HEX_COLS, cell.y);
}

vec2 hex_centre(ivec2 cell) {
	return vec2(HEX_WIDTH * (float(cell.x) + 0.5 * float(cell.y & 1)), ROW_SPACING * float(cell.y));
}

// The neighbour in direction 0-5: right, lower right, lower left, left,
// upper left, upper right (the same order as HexGrid.neighbour).
ivec2 hex_neighbour(ivec2 cell, int dir) {
	bool odd = (cell.y & 1) == 1;
	ivec2 d;
	if (dir == 0) { d = ivec2(1, 0); }
	else if (dir == 1) { d = odd ? ivec2(1, 1) : ivec2(0, 1); }
	else if (dir == 2) { d = odd ? ivec2(0, 1) : ivec2(-1, 1); }
	else if (dir == 3) { d = ivec2(-1, 0); }
	else if (dir == 4) { d = odd ? ivec2(0, -1) : ivec2(-1, -1); }
	else { d = odd ? ivec2(1, -1) : ivec2(0, -1); }
	return cell + d;
}

// Which side of its hex a point is nearest to (0-5, the same numbering as
// hex_neighbour: the neighbour on the other side of that edge).
int hex_nearest_side(vec2 world, ivec2 cell) {
	vec2 d = world - hex_centre(cell);
	float angle = atan(d.y, d.x);  // y points down the map
	return int(floor(mod(angle + PI / 6.0, 2.0 * PI) / (PI / 3.0))) % 6;
}

// Distance from a point to the edge of its hex, in km (0 on the edge).
float hex_edge_distance(vec2 world, ivec2 cell) {
	vec2 d = abs(world - hex_centre(cell));
	return HEX_INRADIUS - max(d.x, d.x * 0.5 + d.y * 0.8660254);
}

// The country id stored for a hex in a one-pixel-per-hex owner picture
// (0 = nobody). Off the map counts as nobody.
int hex_owner(sampler2D owners, ivec2 cell) {
	if (!hex_on_map(cell)) { return 0; }
	return int(round(texelFetch(owners, hex_wrap(cell), 0).r * 255.0));
}

// The owner for colouring a land pixel. Along coasts, a bit of land can sit
// in a hex whose centre is in the sea (owner 0); it then takes the colour of
// the nearest neighbouring hex that has an owner.
int land_owner(sampler2D owners, vec2 world) {
	ivec2 cell = hex_cell(world);
	int o = hex_owner(owners, cell);
	if (o > 0) { return o; }
	float best = 1e9;
	for (int dir = 0; dir < 6; dir++) {
		ivec2 n = hex_neighbour(cell, dir);
		int no = hex_owner(owners, n);
		float dist = distance(world, hex_centre(n));
		if (no > 0 && dist < best) { best = dist; o = no; }
	}
	return o;
}
