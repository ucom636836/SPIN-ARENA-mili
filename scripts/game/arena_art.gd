extends RefCounted

# Source coordinates span the 300 mm playable diameter. Keep the rail annulus clear.
const BASE := ["334467", "376589", "713541"]
const CENTER := ["697ba1", "83bed0", "bc6546"]
const INK := ["9ae5ff", "d2ffff", "ffbf63"]
static var cache := {}

static func motif(field: int) -> String:
    match field:
        0:
            return '<ellipse cx="500" cy="500" rx="258" ry="95"/><circle cx="740" cy="465" r="8" fill="#ffffff"/>'
        1:
            return '<path d="M500 455V205 M469 235L500 266 531 235 M446 274L500 328 554 274 M425 370L500 410 575 370 M500 205L485 222 M500 205L515 222"/>'
        _:
            return '<path d="M485 452L460 410 489 346 467 317 512 242 509 204 M489 346L550 312 560 286 604 265 M467 317L424 300 404 261"/><path stroke-width="9" opacity=".25" d="M460 410L489 346 467 317 512 242"/>'

static func artwork(field: int) -> Image:
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1000 1000">'
    svg += '<defs><radialGradient id="b"><stop stop-color="#%s"/><stop offset="1" stop-color="#%s"/></radialGradient></defs>' % [CENTER[field], BASE[field]]
    svg += '<rect width="1000" height="1000" fill="url(#b)"/><g stroke="#%s" fill="none" stroke-width="3">' % INK[field]
    var count: int = [3, 6, 7][field]
    for i in count:
        svg += '<g opacity=".40" transform="rotate(%f 500 500)">%s</g>' % [360.0 * i / count, motif(field)]
    svg += '<circle cx="500" cy="500" r="298" opacity=".42"/><circle cx="500" cy="500" r="390" opacity=".32"/>'
    svg += '<circle cx="500" cy="500" r="62" fill="#%s" stroke-width="5"/><circle cx="500" cy="500" r="51" opacity=".52"/>' % BASE[field]
    for i in 72:
        var start := 212 if i % 6 == 0 else 223
        svg += '<path opacity=".58" transform="rotate(%d 500 500)" d="M500 %dV234"/>' % [5 * i, start]
    for i in 3:
        svg += '<path fill="#%s" stroke="none" transform="rotate(%d 500 500)" d="M496 462L529 485 504 478 480 495Z"/>' % [INK[field], i * 120]
    svg += '</g></svg>'
    var image := Image.new()
    if image.load_svg_from_string(svg) != OK:
        return null
    return image

static func apply(mat: StandardMaterial3D, field: int) -> void:
    if not cache.has(field):
        var image := artwork(field)
        if image == null:
            return
        image.generate_mipmaps()
        cache[field] = ImageTexture.create_from_image(image)
    mat.albedo_texture = cache[field]
    mat.albedo_color = Color.WHITE
    mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    mat.texture_repeat = false
    mat.roughness = 0.48
    mat.metallic = 0.12
