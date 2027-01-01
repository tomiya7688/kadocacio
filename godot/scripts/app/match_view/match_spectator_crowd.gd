# {
#   責務: [MatchSpectatorCrowd: Python版 build_stadium_crowd と roll_special_spectators を移植し、観客の席と色、レア観客を決めます]
#   フィールド: [SPECTATOR_COLORS: 一般観客の色の候補; SPECIAL_SPECTATOR_CHANCE: レア観客1種ごとの出現確率; CROWD_SEED: 既定の観客配置の乱数seed; DEFAULT_COUNT: 既定の観客数; RARE_SEATS: レア観客の固定席(x,y,size); SPECIAL_KINDS: レア観客の種類の順]
# }
class_name MatchSpectatorCrowd
extends RefCounted
## Python版 scripts/app/stadium_system.py の観客生成を、CPython互換の乱数列で再現します。Nodeは持ちません。

const SPECTATOR_COLORS: Array[Color] = [
	Color8(222, 68, 66),
	Color8(66, 132, 213),
	Color8(246, 190, 49),
	Color8(255, 250, 232),
	Color8(76, 87, 102),
]
const SPECIAL_SPECTATOR_CHANCE: float = 0.04
const CROWD_SEED: String = "824"
const DEFAULT_COUNT: int = 360
const RARE_SEATS: Array[Vector3i] = [
	Vector3i(144, 175, 25),
	Vector3i(312, 139, 22),
	Vector3i(520, 187, 28),
	Vector3i(752, 151, 23),
	Vector3i(864, 199, 29),
]
const SPECIAL_KINDS: Array[String] = ["kadoka", "maru"]


# {
#   責務: [build: 観客の席を重複なしで選び、各席に一般観客の色を割り当てます]
#   処理: [1: 席一覧を幅から作ります; 2: 個数を0以上席数以下に丸めて重複なしで抽選します; 3: 席ごとに色の添字を一様に選びます]
#   引数: [rng: 乱数列。消費されます; width: Python版のスタンド座標系での幅; count: 観客の人数。範囲外は丸めます]
#   戻り値: [Array[Dictionary]: 各要素は position(Vector2i) と color_index(int) を持つ観客の配列]
# }
static func build(rng: PythonRandomStream, width: int, count: int = DEFAULT_COUNT) -> Array[Dictionary]:
	var slots: Array[Vector2i] = MatchSpectatorSeats.slots(width)
	var occupied: Array = rng.sample(slots, mini(maxi(0, count), slots.size()))
	var result: Array[Dictionary] = []
	for seat: Vector2i in occupied:
		# 色は配列の要素ではなく添字で抽選し、Python版の choice と同じ消費にします。
		var color_index: int = rng.randrange(SPECTATOR_COLORS.size())
		result.append({"position": seat, "color_index": color_index})
	return result


# {
#   責務: [roll_special: レア観客の種類ごとに出現を抽選し、出現した種類へ固定席を割り当てます]
#   処理: [1: 固定席の複製を並べ替えます; 2: 種類の順に確率で出現を判定します; 3: 出現した種類へ末尾の席を取り出して割り当てます]
#   引数: [rng: 乱数列。消費されます; chance: 種類ごとの出現確率]
#   戻り値: [Array[Dictionary]: 各要素は kind(String)、position(Vector2i)、size(int) を持つレア観客の配列]
# }
static func roll_special(rng: PythonRandomStream, chance: float = SPECIAL_SPECTATOR_CHANCE) -> Array[Dictionary]:
	var seats: Array = RARE_SEATS.duplicate()
	rng.shuffle(seats)
	var result: Array[Dictionary] = []
	for kind: String in SPECIAL_KINDS:
		if rng.random() < chance:
			var seat: Vector3i = seats.pop_back()
			result.append({"kind": kind, "position": Vector2i(seat.x, seat.y), "size": seat.z})
	return result
