class_name ViewportThumbnailCapturer
extends Node

## Reads the last rendered viewport frame and prepares it for thumbnail encoding

const WEBP_QUALITY: float = 0.82

var _output_size: Vector2i


func _init(output_size: Vector2i) -> void:
	_output_size = output_size


func _ready() -> void:
	assert(_output_size.x > 0 and _output_size.y > 0, "Invalid thumbnail size in " + name)


## Reads the last finished draw and returns optional CPU-only encoding work
func capture_encoder() -> Callable:
	if DisplayServer.get_name() == "headless" or not RenderingServer.is_render_loop_enabled():
		return Callable()
	var texture: ViewportTexture = get_viewport().get_texture()
	var image: Image = texture.get_image()
	if image == null or image.is_empty():
		return Callable()
	return ViewportThumbnailCapturer.encode_webp.bind(image, _output_size)


## Fits and encodes a detached viewport image on the save worker
static func encode_webp(image: Image, output_size: Vector2i) -> PackedByteArray:
	if image == null or image.is_empty():
		return PackedByteArray()
	var image_size: Vector2i = image.get_size()
	var scale: float = minf(1.0, minf(float(output_size.x) / image_size.x, float(output_size.y) / image_size.y))
	var thumbnail_size: Vector2i = Vector2i((Vector2(image_size) * scale).round()).max(Vector2i.ONE)
	if thumbnail_size != image_size:
		image.resize(thumbnail_size.x, thumbnail_size.y, Image.INTERPOLATE_LANCZOS)
	image.convert(Image.FORMAT_RGB8)
	return image.save_webp_to_buffer(true, WEBP_QUALITY)
