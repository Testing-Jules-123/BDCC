extends GameExtender

const POOL_ID := CharacterPool.Inmates
const OFFSPRING_KEY_FLAG := "grownOffspringChildKey"
const NO_PENDING_GROWTH_CHECK := -2

var handled_children := {}
var last_checked_day := -1
var next_growth_check_day := -1
var last_child_count := -1
var last_player_pregnancy_days := -1
var last_npc_pregnancy_days := -1

func _init():
	id = "GrownOffspringNPCsExtender"

func register(_GES:GameExtenderSystem):
	_GES.register(self, ExtendGame.pcUpdateNonBattleEffects)
	_GES.register(self, ExtendGame.pcHoursPassed)
	_GES.register(self, ExtendGame.npcHoursPassed)
	_GES.register(self, ExtendGame.saveLoadData)

func pcUpdateNonBattleEffects(_pc:Player):
	_check_children_for_growth()

func pcHoursPassed(_pc:Player, _hours):
	_check_children_for_growth()

func npcHoursPassed(_npc:Character, _hours):
	_check_children_for_growth()

func saveData():
	return {
		"handled_children": handled_children,
		"last_checked_day": last_checked_day,
		"next_growth_check_day": next_growth_check_day,
		"last_child_count": last_child_count,
		"last_player_pregnancy_days": last_player_pregnancy_days,
		"last_npc_pregnancy_days": last_npc_pregnancy_days,
	}

func loadData(_data):
	handled_children = SAVE.loadVar(_data, "handled_children", {})
	last_checked_day = SAVE.loadVar(_data, "last_checked_day", -1)
	next_growth_check_day = SAVE.loadVar(_data, "next_growth_check_day", -1)
	last_child_count = SAVE.loadVar(_data, "last_child_count", -1)
	last_player_pregnancy_days = SAVE.loadVar(_data, "last_player_pregnancy_days", -1)
	last_npc_pregnancy_days = SAVE.loadVar(_data, "last_npc_pregnancy_days", -1)

func _check_children_for_growth():
	if(GM.main == null || GM.CS == null):
		return
	var today:int = GM.main.getDays()
	if(last_checked_day == today):
		return
	
	var children:Array = GM.CS.getChildren()
	var current_child_count:int = children.size()
	if(!_needs_growth_scan(today, current_child_count)):
		last_checked_day = today
		return
	
	last_checked_day = today
	last_child_count = current_child_count
	last_player_pregnancy_days = OPTIONS.getPlayerPregnancyTimeDays()
	last_npc_pregnancy_days = OPTIONS.getNPCPregnancyTimeDays()
	next_growth_check_day = NO_PENDING_GROWTH_CHECK
	
	for child in children:
		if(child == null):
			continue
		if(_is_child_archived(child)):
			continue
		var child_key:String = _get_child_key(child)
		if(handled_children.has(child_key)):
			continue
		var maturity_day:int = child.birthDay + _get_growth_days(child)
		if(today < maturity_day):
			_set_next_growth_check_day(maturity_day)
			continue
		var existing_npc_id:String = _find_existing_offspring_npc(child_key)
		if(existing_npc_id != ""):
			handled_children[child_key] = existing_npc_id
			continue
		var new_npc_id:String = _create_npc_from_child(child, child_key)
		if(new_npc_id != ""):
			handled_children[child_key] = new_npc_id

func _needs_growth_scan(today:int, current_child_count:int) -> bool:
	if(current_child_count <= 0):
		next_growth_check_day = -1
		last_child_count = current_child_count
		return false
	if(last_child_count != current_child_count):
		return true
	if(last_player_pregnancy_days != OPTIONS.getPlayerPregnancyTimeDays()):
		return true
	if(last_npc_pregnancy_days != OPTIONS.getNPCPregnancyTimeDays()):
		return true
	if(next_growth_check_day == NO_PENDING_GROWTH_CHECK):
		return false
	if(next_growth_check_day < 0):
		return true
	return today >= next_growth_check_day

func _set_next_growth_check_day(maturity_day:int):
	if(next_growth_check_day < 0 || maturity_day < next_growth_check_day):
		next_growth_check_day = maturity_day

func _is_child_archived(child) -> bool:
	return !(child is Child)

func _get_child_key(child) -> String:
	var species_text:String = "unknown"
	if(child.species is Array):
		species_text = PoolStringArray(child.species).join(",")
	return str(child.uniqueID)+"|"+str(child.birthDay)+"|"+str(child.motherID)+"|"+str(child.fatherID)+"|"+str(child.causerID)+"|"+str(child.gender)+"|"+str(child.name)+"|"+species_text

func _find_existing_offspring_npc(child_key:String) -> String:
	if(GM.main == null):
		return ""
	for character_id in GM.main.getDynamicCharacters():
		var character = GlobalRegistry.getCharacter(character_id)
		if(character != null && character.isDynamicCharacter() && character.getFlag(OFFSPRING_KEY_FLAG, "") == child_key):
			return character_id
	return ""

func _get_growth_days(child) -> int:
	if(child.motherID == "pc" || child.fatherID == "pc" || child.causerID == "pc"):
		return max(1, OPTIONS.getPlayerPregnancyTimeDays() * 3)
	return max(1, OPTIONS.getNPCPregnancyTimeDays() * 3)

func _create_npc_from_child(child, child_key:String) -> String:
	var new_char := DynamicCharacter.new()
	new_char.id = GM.main.generateCharacterID("offspring")
	new_char.npcName = child.name if child.name != "" else _generate_name(child.gender)
	new_char.npcGeneratedGender = _get_child_gender(child)
	new_char.npcSpecies = _get_child_species(child)
	new_char.npcCharacterType = CharacterType.Inmate
	new_char.npcDefaultEquipment = ["CasualClothes", "LaceBra", "LacePanties"]
	new_char.npcSmallDescription = _make_description(new_char, child)
	new_char.setFlag(OFFSPRING_KEY_FLAG, child_key)
	new_char.setFlag("grownOffspringMotherID", child.motherID)
	new_char.setFlag("grownOffspringFatherID", child.fatherID)
	new_char.setFlag("grownOffspringBirthDay", child.birthDay)
	new_char.npcThickness = _blend_int(_get_parent_stat(child.motherID, "thickness", 50), _get_parent_stat(child.fatherID, "thickness", 50), 20)
	new_char.npcFeminity = _blend_int(_get_parent_stat(child.motherID, "femininity", 50), _get_parent_stat(child.fatherID, "femininity", 50), 20)
	_apply_mixed_skin(new_char, child)
	GM.main.addDynamicCharacter(new_char)
	_create_inherited_bodyparts(new_char, child)
	new_char.resetEquipment()
	new_char.updateNonBattleEffects()
	new_char.stamina = new_char.getMaxStamina()
	GM.main.addDynamicCharacterToPool(new_char.getID(), POOL_ID)
	GM.main.addLogMessage("News", new_char.getName()+" has grown enough to enter the prison population as an NPC.")
	return new_char.getID()

func _get_child_species(child) -> Array:
	var result:Array = []
	if(child.species is Array):
		for species_id in child.species:
			if(GlobalRegistry.getSpecies(species_id) != null):
				result.append(species_id)
	if(result.empty()):
		result = _get_valid_parent_species(child.motherID)
	if(result.empty()):
		result = _get_valid_parent_species(child.fatherID)
	if(result.empty()):
		result = [Species.Canine] if GlobalRegistry.getSpecies(Species.Canine) != null else []
	return result

func _get_valid_parent_species(parent_id:String) -> Array:
	var parent = GlobalRegistry.getCharacter(parent_id)
	var result:Array = []
	if(parent == null):
		return result
	for species_id in parent.getSpecies():
		if(GlobalRegistry.getSpecies(species_id) != null):
			result.append(species_id)
	return result

func _get_child_gender(child) -> String:
	if(child.gender in NpcGender.getAll()):
		return child.gender
	return NpcGender.generate()

func _make_description(character:DynamicCharacter, child) -> String:
	return "Grown offspring of "+child.getMotherName()+" and "+child.getFatherName()+". "+Util.getSpeciesName(character.npcSpecies)+". "+NpcGender.getVisibleName(character.npcGeneratedGender)+"."

func _generate_name(gender) -> String:
	if(gender == NpcGender.Male || gender == NpcGender.Peachboy):
		return RNG.randomMaleName()
	return RNG.randomFemaleName()

func _get_parent_stat(parent_id:String, stat_id:String, default_value:int) -> int:
	var parent = GlobalRegistry.getCharacter(parent_id)
	if(parent == null):
		return default_value
	if(stat_id == "thickness"):
		return parent.getThickness()
	return parent.getFemininity()

func _blend_int(a:int, b:int, variance:int) -> int:
	var mid:int = int(round((a + b) / 2.0))
	return clamp(mid + RNG.randi_range(-variance, variance), 0, 100)

func _apply_mixed_skin(character:DynamicCharacter, child):
	character.applyRandomSkin()
	character.pickedSkinRColor = _mix_color(_get_parent_color(child.motherID, 0), _get_parent_color(child.fatherID, 0))
	character.pickedSkinGColor = _mix_color(_get_parent_color(child.motherID, 1), _get_parent_color(child.fatherID, 1))
	character.pickedSkinBColor = _mix_color(_get_parent_color(child.motherID, 2), _get_parent_color(child.fatherID, 2))

func _get_parent_color(parent_id:String, color_index:int) -> Color:
	var parent = GlobalRegistry.getCharacter(parent_id)
	if(parent == null):
		return Color(0.7, 0.7, 0.7)
	var colors:Array = parent.getBaseSkinColors()
	if(color_index >= colors.size()):
		return Color(0.7, 0.7, 0.7)
	return colors[color_index]

func _mix_color(a:Color, b:Color) -> Color:
	var mother_weight:float = RNG.randf_range(0.4, 0.6)
	var father_weight:float = 1.0 - mother_weight
	return Color(
		clamp(a.r * mother_weight + b.r * father_weight + RNG.randf_range(-0.04, 0.04), 0.0, 1.0),
		clamp(a.g * mother_weight + b.g * father_weight + RNG.randf_range(-0.04, 0.04), 0.0, 1.0),
		clamp(a.b * mother_weight + b.b * father_weight + RNG.randf_range(-0.04, 0.04), 0.0, 1.0)
	)

func _create_inherited_bodyparts(character:DynamicCharacter, child):
	var mother = GlobalRegistry.getCharacter(child.motherID)
	var father = GlobalRegistry.getCharacter(child.fatherID)
	for slot in BodypartSlot.getAll():
		var bodypart_id:String = _pick_parent_bodypart_id(slot, character, mother, father)
		if(bodypart_id == ""):
			bodypart_id = _pick_random_valid_bodypart_id(slot, character)
		if(bodypart_id == ""):
			continue
		var bodypart = GlobalRegistry.createBodypart(bodypart_id)
		if(bodypart == null):
			continue
		character.giveBodypartUnlessSame(bodypart)
		bodypart.generateDataFor(character)
		bodypart.generateRandomSkinIfCan(character)
		bodypart.pickedRColor = character.pickedSkinRColor
		bodypart.pickedGColor = character.pickedSkinGColor
		bodypart.pickedBColor = character.pickedSkinBColor
	character.checkSkins(true)

func _pick_parent_bodypart_id(slot, character:DynamicCharacter, mother, father) -> String:
	var possible:Array = []
	for parent in [mother, father]:
		if(parent == null || !parent.hasBodypart(slot)):
			continue
		var parent_part = parent.getBodypart(slot)
		if(parent_part != null && _bodypart_allowed(parent_part.id, slot, character)):
			possible.append(parent_part.id)
	return RNG.pick(possible) if !possible.empty() else ""

func _pick_random_valid_bodypart_id(slot, character:DynamicCharacter) -> String:
	var possible := Bodypart.findPossibleBodypartIDs(slot, character, character.npcSpecies, character.npcGeneratedGender)
	return RNG.pickWeightedPairs(possible) if !possible.empty() else ""

func _bodypart_allowed(bodypart_id:String, slot, character:DynamicCharacter) -> bool:
	var possible := Bodypart.findPossibleBodypartIDs(slot, character, character.npcSpecies, character.npcGeneratedGender)
	for pair in possible:
		if(pair[0] == bodypart_id && pair[1] > 0.0):
			return true
	return false
