extends Node
## Bakes the tileable noise volumes on the GPU at start-up, so the project
## ships without a single binary texture.

const VOLUME := 128
const ATLAS := Vector2i(16, 8)
const FLAT := 1024

var volume: ImageTexture3D
var flat: ImageTexture
var leaves: ImageTexture


func bake() -> void:
	var a := _viewport(Vector2i(VOLUME * ATLAS.x, VOLUME * ATLAS.y), preload("res://shaders/noise_bake_3d.gdshader"))
	var b := _viewport(Vector2i(FLAT, FLAT), preload("res://shaders/noise_bake_2d.gdshader"))
	var l := _viewport(Vector2i(512, 512), preload("res://shaders/leaf_bake.gdshader"))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw

	var atlas := a.get_texture().get_image()
	atlas.convert(Image.FORMAT_RGBA8)
	var slices: Array[Image] = []
	for i in ATLAS.x * ATLAS.y:
		var cell := Vector2i(i % ATLAS.x, i / ATLAS.x)
		slices.append(atlas.get_region(Rect2i(cell * VOLUME, Vector2i(VOLUME, VOLUME))))
	volume = ImageTexture3D.new()
	volume.create(Image.FORMAT_RGBA8, VOLUME, VOLUME, slices.size(), false, slices)

	flat = _mipmapped(b)
	leaves = _mipmapped(l)

	a.queue_free()
	b.queue_free()
	l.queue_free()


func _viewport(size: Vector2i, shader: Shader) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = size
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var rect := ColorRect.new()
	rect.size = Vector2(size)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	rect.material = mat
	vp.add_child(rect)
	add_child(vp)
	return vp


func _mipmapped(vp: SubViewport) -> ImageTexture:
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
