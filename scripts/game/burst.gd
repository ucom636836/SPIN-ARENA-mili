extends RefCounted

# Dimensionless fatigue from the peak net impulse of each distinct contact.
# One strong collision or several smaller ones can release the lock.
var damage := Vector2.ZERO
var strength := Vector2.ONE
var peak := 0.0
var enabled := false


static func threshold(blades: int) -> float:
    return 1.6 + 0.11 * (blades - 3)


func reset(active: bool, left: int, right: int) -> void:
    enabled = active
    damage = Vector2.ZERO
    peak = 0
    strength = Vector2(threshold(left), threshold(right))


func sample(contact: bool, dv: float) -> int:
    if not enabled:
        return 0
    if not contact:
        peak = 0
        return 0
    if dv <= peak:
        return 0
    var increment := maxf(0, dv - 0.65) ** 2 - maxf(0, peak - 0.65) ** 2
    peak = dv
    for i in 2:
        damage[i] += increment / (strength[i] - 0.65) ** 2
    return (1 if damage.x >= 1 else 0) | (2 if damage.y >= 1 else 0)
