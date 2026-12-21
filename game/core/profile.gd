extends RefCounted

const SAVE_VERSION = 2
const SAVE_STORE = preload("res://core/save_store.gd")
const CAMPAIGN = preload("res://core/campaign.gd")
const HANGAR = ["Kestrel","Wasp","Vector","Talon"]
const COSTS = [0,350,750,1200]
const STATS = [[1.0,1.0,1.0],[0.97,1.25,0.94],[1.18,1.08,1.0],[1.12,1.02,1.34]]
const RANKS = ["Cadet","Pilot","Lieutenant","Captain","Major","Commander","Ace"]
var data = {"xp":0,"credits":0,"owned":["Kestrel"],"selected":"Kestrel","upgrades":{"speed":0,"armor":0,"missiles":0,"flares":0},"cleared":[],"scores":[],"campaign":{}}
var campaign = CAMPAIGN.new()
var path = "user://pilot.json"
var payout = [0,0]

func load_profile():
	var result = SAVE_STORE.read_json(path,SAVE_VERSION)
	if not result.found: return
	var v = result.data
	for key in ["xp","credits"]:
		if typeof(v.get(key)) in [TYPE_INT,TYPE_FLOAT]: data[key] = maxi(0,int(v[key]))
	if typeof(v.get("owned"))==TYPE_ARRAY:
		for kind in HANGAR:
			if kind in v.owned and kind not in data.owned: data.owned.append(kind)
	if v.get("selected") in data.owned: data.selected = v.selected
	if typeof(v.get("upgrades"))==TYPE_DICTIONARY:
		for k in data.upgrades:
			if typeof(v.upgrades.get(k)) in [TYPE_INT,TYPE_FLOAT]: data.upgrades[k]=clampi(int(v.upgrades[k]),0,4)
	for key in ["cleared","scores"]:
		if typeof(v.get(key))==TYPE_ARRAY:
			for x in v[key]:
				if typeof(x) in [TYPE_INT,TYPE_FLOAT]: data[key].append(int(x))
	if typeof(v.get("campaign")) == TYPE_DICTIONARY:
		campaign.load_state(v.get("campaign"))
		data.campaign = campaign.to_dict()

func save():
	data.campaign = campaign.to_dict()
	return SAVE_STORE.write_json(path,data,SAVE_VERSION)

func rank_name(): return RANKS[mini(6,int(data.xp/500))]
func level_of(key): return int(data.upgrades.get(key,0))
func price(key): return 125*(1+level_of(key))
func fit(f):
	var stats = STATS[HANGAR.find(data.selected)]
	f.power = stats[0]+0.09*level_of("speed")
	f.agility = stats[1]
	f.armor = stats[2]+0.15*level_of("armor")

func buy(key):
	if key in HANGAR:
		if key not in data.owned:
			var cost = COSTS[HANGAR.find(key)]
			if data.credits<cost: return false
			data.credits -= cost
			data.owned.append(key)
		data.selected = key
	elif key in data.upgrades:
		if level_of(key)>=4 or data.credits<price(key): return false
		data.credits -= price(key)
		data.upgrades[key] += 1
	else: return false
	return save()

func reward(won,id,score):
	payout = [0,0]
	if id==6: return
	if id==7:
		data.scores.append(int(score))
		data.scores.sort()
		data.scores.reverse()
		data.scores = data.scores.slice(0,5)
	# Arena rankings and rewards use points earned in completed play.
	if id==7: won=false
	var first = won and id not in data.cleared
	if first: data.cleared.append(id)
	payout = [int(score*0.42)+(250 if won else 0), int(score*0.24)+(250 if first else (95 if won else 0))]
	data.xp += payout[0]
	data.credits += payout[1]
	if not save(): push_warning("Could not save pilot profile")
