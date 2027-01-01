"""Writes the settings of every gun ported from the FA:S 2 models and builds it:
  python tools/port_gun/make_fas.py <folder holding the FA:S models/, materials/ and sound/> <work folder> [gun ...]
     from the project root. Without names all guns. Each gets tools/port_gun/<gun>.json and game/art/<gun>/.
"""
import json
import os
import subprocess
import sys

import numpy as np

exec(open("tools/port_gun/build_gun.py", encoding="utf-8").read().replace("\nmain()\n", "\n"))

SCALE = 0.019 # the pack's units to meters, the same for every gun so the hands stay one size
TURN = np.array([[-1, 0, 0], [0, 0, 1], [0, 1, 0]], float)
# the M249's belt bends link by link, and its feed works are in the lid
BELT = {"%s%02d" % (bone, i): "Belt%d" % i for bone in ("AmmoBelt", "Bullet", "CartridgeRim") for i in range(1, 13)}
BELT.update({"BeltEnd*": "BeltEnd", "Ammobox*": "Magazine", "LidLatch*": None}) # the latches are rods that reach far out of the open lid
BELT.update({name: "Selector" for name in ("Delinker", "FeedLever", "FeedGear", "Prawl*", "LidCover", "DustcoverSpring*", "M249Sight*", "LinkCover*", "LoadedBeltIndicator*")})

# name -> the model and what its bones are. "clips": the game's name -> the model's
GUNS = {
    "m1911": dict(model="pistols/m1911", shove=[-0.02, 0.13, -0.11], easy_wrists=True, gone={"reload_empty": [0.45, 0.54]},
                  dip={"reload": {"times": [0.36, 0.48, 0.56, 0.72], "depth": 0.35}, "reload_empty": {"times": [0.3, 0.44, 0.56, 0.72], "depth": 0.35, "magazine_from": 0.45}},
                  frame="Frame_BONE", idle="Idle", pistol=True,
                  parts={"Bolt": "Slide_BONE", "Magazine": "Magazine_BONE", "Trigger": "Trigger_BONE", "Selector": "Safety_BONE"},
                  extra={"Bullet_BONE": "Magazine", "Suppressor_BONE": None},
                  clips={"reload": "Reload", "reload_empty": "Reload_Empty", "fire": "Fire1", "raise": "Draw", "lower": "Holster"}, locked="Fire_Last"),
    "glock20": dict(model="pistols/glock20", shove=[-0.02, 0.13, -0.11], easy_wrists=True, gone={"reload_empty": [0.55, 0.67]},
                    dip={"reload": {"times": [0.55, 0.75, 1.54, 1.74], "depth": 0.3}, "reload_empty": {"times": [0.2, 0.45, 1.1, 1.3], "depth": 0.4, "magazine_from": 0.55}},
                    frame="glock_main", idle="idle", pistol=True,
                    parts={"Bolt": "glock_slide", "Magazine": "glock_magazine", "Trigger": "glock_trigger"},
                    extra={"glock_bullet_indicator": "Bolt", "glock_bullet": "Magazine", "glock_magazine_2": None, "glock_bullet_2": None},
                    choose={"Barrel": 0, "Sights": 0, "Slide": 0},
                    clips={"reload": "reload", "reload_empty": "reload_empty", "fire": "fire_1", "raise": "draw", "lower": "holster"}, locked="fire_last"),
    "deagle": dict(model="pistols/deagle", shove=[-0.02, 0.13, -0.11], easy_wrists=True, gone={"reload_empty": [0.84, 1.04]},
                   dip={"reload": {"times": [0.76, 0.92, 1.2, 1.36], "depth": 0.4}, "reload_empty": {"times": [0.15, 0.4, 1.2, 1.36], "depth": 0.4, "magazine_from": 0.97}},
                   frame="frame", idle="idle", pistol=True,
                   parts={"Bolt": "SLIDE", "Magazine": "MAG", "Trigger": "trigger"}, extra={"Bullets": "Magazine", "bulletsingle": None},
                   clips={"reload": "reload", "reload_empty": "reload_empty", "fire": "fire1", "raise": "deploy", "lower": "holster"}, locked="fire_last"),
    "uzi": dict(model="smgs/uzi", shove=[-0.01, 0.07, -0.03], easy_wrists=True,
                dip={"reload": {"times": [1.38, 1.6, 1.9, 2.15], "depth": 0.35}, "reload_empty": {"times": [2.12, 2.3, 2.42, 2.6], "depth": 0.35}},
                frame="frame", idle="idle",
                parts={"Bolt": "chargingbone", "Magazine": "magbone", "Trigger": "triggerbone", "Selector": "safetybone"}, extra={"bulletbone": "Magazine"},
                clips={"reload": "reload", "reload_empty": "reload_empty", "fire": "shoot1", "raise": "draw", "lower": "holster"}),
    "mp5": dict(model="smgs/mp5", shove=[0, 0, 0], easy_wrists=True,
                dip={"reload": {"times": [1.0, 1.24, 1.46, 1.66], "depth": 0.35}, "reload_empty": {"times": [1.3, 1.5, 1.84, 2.02], "depth": 0.35}},
                frame="Dummy01", idle="idle1", nudge=[0, 0.045, -0.07],
                parts={"Bolt": "Bone09", "Magazine": "Dummy04", "Trigger": "Bone07"},
                extra={"Bone17": "Magazine", "Bone19": "Magazine", "Bone21": "Magazine", "Dummy09": None, "Bone31": None, "Bone33": None, "Bone35": None},
                choose={"receiver": 0, "handguard": 0, "stock": 0, "mag": 0},
                clips={"reload": "reload", "reload_empty": "reload_empty", "fire": "shoot", "raise": "deploy", "lower": "holster"}),
    "m870": dict(grip=0.8, shove=[0, 0, 0], model="shotguns/870", frame="Body", idle="idle", yaw=1.72, muzzle=[0, -0.0045, -0.6172],
                 parts={"Bolt": "pump", "Magazine": "shell01", "Trigger": "trigger", "Selector": "shellinsert"}, extra={"shell02": None}, choose={"shell": 0},
                 rest={"Magazine": ["reload", 20]}, moves={"load_shell": {"Magazine": [0.05, 9, True]}},
                 clips={"fire": "fire02", "work_bolt": "pump02", "reload": "reload", "reload_empty": "reload_end_pump", "load_start": "reload_start",
                        "load_shell": "reload", "load_end": "reload_end", "load_end_empty": "reload_end_pump", "raise": "draw", "lower": "holster"}),
    "svd": dict(grip=0.8, shove=[0, 0, 0], easy_wrists=True, model="support/svd", frame="SVD Receiver", idle="idle", nudge=[-0.045, -0.01, -0.145],
                parts={"Bolt": "Magazine001", "Magazine": "Magazine", "Selector": "Safety"}, extra={},
                clips={"reload": "reload", "reload_empty": "reload_empty", "fire": "fire", "raise": "deploy", "lower": "holster"}),
    "m24": dict(grip=0.8, shove=[0, 0, 0], model="support/m24", frame="Dummy04", idle="idle", nudge=[0, 0.0035, 0.0145],
                parts={"Bolt": "Bone05", "Magazine": "Bone15", "Trigger": "Bone07", "Round2": "Bone79", "Round3": "Bone81", "Round4": "Bone83", "Round5": "Bone85"},
                extra={"Dummy05": "Bolt", "Bone17": "Bolt"}, choose={"Cartridge": 0, "Bipod": 0, "Rail": 0},
                rest={part: ["reload_empty", 180] for part in ("Magazine", "Round2", "Round3", "Round4", "Round5")},
                moves={"work_bolt": {"Round3": [0, 0.9]}, "reload": {"Round2": [2.1, 4.1, True], "Round5": [2.1, 4.1, True], "Round3": [0, 4.1]},
                       "reload_empty": {part: [1.05, 9, True] for part in ("Magazine", "Round2", "Round3", "Round4", "Round5")}},
                clips={"reload": "reload_2", "reload_empty": "reload_empty", "fire": "fire", "work_bolt": "cock01", "raise": "draw", "lower": "holster"}),
    "m249": dict(grip=0.8, shove=[0, 0, 0], model="support/m249", frame="Base", idle="idle1",
                 parts={"Bolt": "ChargingHandle", "Magazine": "Ammobox", "Trigger": "Trigger", "Selector": "Lid", "BeltEnd": "BeltEnd03",
                        **{"Belt%d" % i: "AmmoBelt%02d" % i for i in range(1, 13)}}, extra=BELT,
                 choose={"Belt": 0, "Sights": 0, "Barrel": 0, "Grip": 0, "Magazine": 0, "Stock": 0, "cover": 0, "heatshield": 0},
                 clips={"reload": "reload", "reload_empty": "reload_empty", "fire": "fire1", "raise": "deploy", "lower": "holster"}),
    "m79": dict(grip=0.8, shove=[0, 0, 0], easy_wrists=True, gone={clip: [1.85, 2.1] for clip in ("reload", "reload_empty")}, model="explosives/m79", frame="m79_frame", idle="idle", muzzle=[0, 0.0155, -0.488],
                parts={"Bolt": "m79_tube", "Magazine": "m79_grenade", "Trigger": "m79_trigger", "Selector": "m79_barrel_lock"},
                extra={"m79_sight": "Bolt", "m79_warhead": "Magazine"}, cut="m79_warhead",
                fold={"part": "Bolt", "above": 0.15, "near": [-0.33, -0.2], "hinge": [0.0555, -0.2715], "angle": -90}, # the long-range leaf lies down
                clips={"reload": "reload", "reload_empty": "reload", "fire": "shoot", "raise": {"from": "deploy", "frames": [6, 46]}, "lower": "holster"}),
    "rpk": dict(model="support/rpk", shove=[0, 0, 0], easy_wrists=True, gone={"reload_empty": [1.42, 1.8]}, frame="RPK BipodPivot", idle="idle",
                parts={"Bolt": "Bolt", "Magazine": "Magazine", "Trigger": "Trigger", "Selector": "Selector"},
                extra={"Cartridge01": "Magazine", "Cartridge02": "Magazine", "SpareMagazine": None, "Cartridge03": None, "Cartridge04": None, "BipodLeft": None, "BipodRight": None, "BipodLatch": None},
                choose={"mag": 0, "hg": 0},
                clips={"reload": "reload", "reload_empty": "reload_empty", "fire": "fire1", "raise": "deploy", "lower": "holster"}),
    "bizon": dict(model="smgs/bizon", shove=[0, 0, 0], easy_wrists=True, frame="Framebone", idle="idle",
                  parts={"Bolt": "boltbone", "Magazine": "magbone", "Trigger": "triggerbone", "Selector": "safetybone"}, extra={"mag2bone": None},
                  choose={"hg": 0},
                  clips={"reload": "reload", "reload_empty": "reload_empty", "fire": "fire", "lower": "holster",
                         # its own deploy starts behind the eye and swings the gun through the view
                         "raise": {"from": "holster", "frames": [31, 0], "seconds": 0.45}}),
    "g36c": dict(model="rifles/g36c", shove=[0, 0, 0], easy_wrists=True, open_bolt=["reload_empty", 0], frame="Dummy01", idle="idle",
                 parts={"Bolt": "Dummy02", "Magazine": "Dummy06", "Trigger": "Bone03"}, extra={"Dummy03": "Bolt", "Dummy10": "Magazine", "Dummy08": None, "Dummy09": None},
                 choose={"mag": 0},
                 clips={"reload": "reload", "reload_empty": "reload_empty", "fire": "fire1", "raise": "deploy", "lower": "holster"}),
}


# gun -> its sounds' name in the game (the core's order), the recordings' folder, then shot, distant shot, magazine out, out when empty, in, bolt
SOUNDS = {
    "m1911": ("pistol", "1911", "1911_fire1", "1911_distance_fire1", "1911_magout", "1911_magout_empty", "1911_magin", "1911_sliderelease"),
    "glock20": ("glock", "glock20", "glock20_fire1", "glock20_distance_fire1", "glock20_magout", "glock20_magout_empty", "glock20_magin", "glock20_sliderelease"),
    "deagle": ("deagle", "deserteagle", "de_fire1", "de_distance_fire1", "de_magout", "de_magout_empty", "de_magin", "de_sliderelease"),
    "uzi": ("smg", "uzi", "uzi_fire1", "uzi_distance_fire1", "uzi_magout", "uzi_magout_empty", "uzi_magin", "uzi_boltforward"),
    "mp5": ("mp5", "mp5", "mp5_fire1", "mp5_distance_fire1", "mp5_magout", "mp5_magout_empty", "mp5_magin", "mp5_boltforward"),
    "m870": ("shotgun", "rem870", "rem870_fire1", "rem870_distance_fire1", None, None, None, None),
    "svd": ("dmr", "svd", "svd_fire1", "svd_distance_fire1", "svd_magout", "svd_magout_empty", "svd_magin", "svd_boltforward"),
    "m24": ("sniper", "m24", "m24_fire1", "m24_distance_fire1", "m24_boltback", "m24_boltback", "m24_insert1", "m24_boltforward"),
    "m249": ("lmg", "m249", "m249_fire1", "m249_distance_fire1", "m249_boxremove", "m249_boxremove", "m249_boxinsert", "m249_charge"),
    "m79": ("launcher", "explosive_m79", "m79_fire1", "m79_distance_fire1", "m79_open", "m79_open", "m79_insert", "m79_close"),
    "rpk": ("rpk", "rpk47", "rpk47_fire1", "rpk47_distance_fire1", "rpk47_magout", "rpk47_magout_empty", "rpk47_magin", [["rpk47_boltback", 0], ["rpk47_boltforward", 0.25]]),
    "bizon": ("bizon", "bizon", "bizon_fire1", "bizon_distance_fire1", "bizon_magout", "bizon_magout_empty", "bizon_magin", "bizon_boltpull"),
    "g36c": ("g36c", "g36c", "g36c_fire1", "g36c_distance_fire1", "g36c_magout", "g36c_magout_empty", "g36c_magin", [["g36c_handle", 0], ["g36c_boltforward", 0.2]]),
}


# and what else there is to hear of a gun: the game's file -> recording
MORE_SOUNDS = {
    "m870": {"shell_in_shotgun_1": "rem870_insert1", "shell_in_shotgun_2": "rem870_insert2", "shell_in_shotgun_3": "rem870_insert3",
             "pump_back_shotgun": "rem870_pump_back1", "pump_forward_shotgun": "rem870_pump_forward1"},
    "svd": {"bolt_back_dmr": "svd_boltback"},
    "uzi": {"bolt_back_smg": "uzi_boltback"},
    "mp5": {"bolt_back_mp5": "mp5_boltback"},
    "m24": {"bolt_up_sniper": "m24_boltup", "bolt_down_sniper": "m24_boltdown", **{"load_sniper_%d" % i: "m24_insert%d" % i for i in range(1, 6)}},
    "m249": {"lid_open_lmg": "m249_lidopen", "belt_out_lmg": "m249_beltremove", "belt_in_lmg": "m249_beltload", "lid_close_lmg": "m249_lidclose"},
    "m79": {"shell_out_launcher": "m79_remove"},
}


def sounds_of(name):
    """What gun_sounds.py writes: the game's file -> recording, seconds, loudness."""
    own, _, shot, far, out, empty, into, rack = SOUNDS[name]
    wanted = {}
    for i in range(1, 5):
        wanted["shot_%s_%d" % (own, i)] = [shot + ".wav", 1.4, -18.7]
    for i in (1, 2):
        wanted["far_%s_%d" % (own, i)] = [far + ".wav", 1.6, -25.2]
        # the recording has the room in it already
        wanted["tail_in_%s_%d" % (own, i)] = wanted["tail_out_%s_%d" % (own, i)] = [None, 0.05, None]
    for file, recording in (("mag_out", out), ("mag_out_empty", empty), ("mag_in", into), ("rack", rack)):
        if recording:
            layers = recording + ".wav" if isinstance(recording, str) else [[name + ".wav", at] for name, at in recording]
            wanted["%s_%s" % (file, own)] = [layers, 1.2, None]
    for file, recording in MORE_SOUNDS.get(name, {}).items():
        wanted[file] = [recording + ".wav", 1.2, None]
    return wanted


def trigger_of(glb):
    """Middle of the trigger in a gun file, in its own space."""
    p = glb.mesh("Trigger")[0]
    return (p.min(0) + p.max(0)) / 2


def settings(name, about, move):
    template = "pistol/pistol" if about.get("pistol") else "rifle/rifle"
    bones = {bone: part for part, bone in about["parts"].items()}
    bones.update(about.get("extra", {}))
    clips = {clip: {"from": source} if isinstance(source, str) else dict(source) for clip, source in about["clips"].items()}
    if "locked" in about:
        clips["locked"] = {"from": about["locked"], "still": True}
    if "open_bolt" in about: # a clip and the frame of it that shows the bolt held back after the last round
        clips["locked"] = {"from": about["open_bolt"][0], "frames": [about["open_bolt"][1]] * 2, "still": True}
    for clip, how in about.get("dip", {}).items():
        clips[clip]["dip"] = how
    for clip, seconds in about.get("gone", {}).items():
        clips[clip]["gone"] = seconds
    # a shot's own movement is long and large in the source: shorter, and only a little of it in the hands
    clips["fire"].update(seconds=0.3, strength=0.35)
    for clip, parts in about.get("moves", {}).items():
        clips[clip]["moves"] = parts
    more = {key: about[key] for key in ("yaw", "rest", "fold", "grip", "cut", "shove") if key in about}
    return {**more, "source": "ARC9 FA:S 2 (weapons/fas/%s), supplied locally" % about["model"], "vmt": True, "wood_by_color": True,
            "scale": SCALE, "move": [round(float(v), 4) for v in move], "frame": about["frame"], "idle": about["idle"], "bones": bones,
            "parts": about["parts"], "choose": about.get("choose", {}), "old": "game/art/%s.glb" % template, "old_pictures": "game/art/" + template,
            "keep": [], "out": "game/art/%s/%s" % (name, name), "plastic_magazine": False, **({"easy_wrists": True} if about.get("easy_wrists") else {}),
            "maps": {"color": "color.png", "normal": "normal.png", "roughness": "rough.png", "metal": "metal.png", "open": "open.png"},
            "clips": clips, "gun_sounds": sounds_of(name)}


def run(*words):
    done = subprocess.run([sys.executable, *words], capture_output=True, text=True)
    if done.returncode:
        raise SystemExit("%s failed:\n%s" % (words[0], (done.stdout + done.stderr)[-1500:]))
    return done.stdout


def build(name, source, work):
    about = GUNS[name]
    model = "%s/models/weapons/fas/%s" % (source, about["model"])
    folder = "%s/%s" % (work, name)
    os.makedirs(folder, exist_ok=True)
    os.makedirs("game/art/" + name, exist_ok=True)
    path = "tools/port_gun/%s.json" % name
    move = np.zeros(3)
    json.dump(settings(name, about, move), open(path, "w", encoding="utf-8"), indent=2)
    run("tools/port_gun/from_mdl.py", path, model, source, folder)
    # the gun goes where the game's own trigger is, so every gun sits alike in view
    parts = Glb(folder + "/parts.glb")
    old = Glb(settings(name, about, move)["old"] + "")
    if "Trigger" in about["parts"]:
        move = trigger_of(old) - trigger_of(parts)
    else: # no trigger of its own: where the grip is, just ahead of the shooting hand
        low = parts.mesh("Rifle")[0]
        move = np.array([0, 0.02 - np.median(low[:, 1]), 0.18 - np.percentile(low[:, 2], 75)])
    move = move + np.array(about.get("nudge", [0, 0, 0])) # where the model's trigger bone is not its trigger
    wanted = settings(name, about, move)
    json.dump(wanted, open(path, "w", encoding="utf-8"), indent=2)
    run("tools/port_gun/from_mdl.py", path, model, source, folder)
    # where the front end of the barrel is, and the port the case leaves by
    p = Glb(folder + "/parts.glb")
    body = p.mesh("Rifle")[0]
    front = body[body[:, 2] < body[:, 2].min() + 0.012]
    muzzle = [0, float((front[:, 1].min() + front[:, 1].max()) / 2), float(body[:, 2].min() - 0.002)]
    muzzle = about.get("muzzle", muzzle) # where the barrel is not the frame's foremost part
    bolt = p.mesh("Bolt")[0]
    ejector = [float(bolt[:, 0].max()), float(bolt[:, 1].mean()), float(bolt[:, 2].mean())]
    wanted["nodes"] = {"Muzzle": [round(v, 4) for v in muzzle], "Ejector": [round(v, 4) for v in ejector], "Torch": [-0.03, round(muzzle[1], 4), round(muzzle[2] + 0.12, 4)]}
    json.dump(wanted, open(path, "w", encoding="utf-8"), indent=2)
    run("tools/port_gun/build_gun.py", path, folder)
    print(name, "move", wanted["move"], "muzzle", wanted["nodes"]["Muzzle"])
    print(run("tools/port_gun/anim_from_mdl.py", path, model))
    run("tools/port_gun/gun_sounds.py", path, "%s/sound/weapons/fas/%s" % (source, SOUNDS[name][1]))
    picture = "game/art/%s/%s.glb.import" % (name, name)
    if not os.path.exists(picture):
        params = open("game/art/ak47/ak47.glb.import", encoding="utf-8").read()
        open(picture, "w", encoding="utf-8").write('[remap]\n\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\n\n' + params[params.index("[params]"):])


if __name__ == "__main__":
    for gun in sys.argv[3:] or GUNS:
        build(gun, sys.argv[1], sys.argv[2])
