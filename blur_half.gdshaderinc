// Which half of a blur ring this draw is (Planet.pair_blur_ring).
//
// A blur ring is drawn twice from the same mesh, so the two halves can be sorted apart: once its
// faces turned out from the centre it goes round (blur_half > 0), and once its faces turned in
// (blur_half < 0).  0 draws it all.  Which way a face turns is judged in the ring's own frame,
// whose origin is that centre: by the sign of its normal along its position, interpolated, so a
// tube's smooth cross-section is cut cleanly between the two and every fragment is drawn once.
//
// The shader that includes this writes v_blur_side in its vertex function:
//     v_blur_side = dot(NORMAL, VERTEX);

instance uniform float blur_half = 0.0;

varying float v_blur_side;

bool in_blur_half() {
	if (blur_half > 0.5) {
		return v_blur_side >= 0.0;
	}
	if (blur_half < -0.5) {
		return v_blur_side < 0.0;
	}
	return true;
}
