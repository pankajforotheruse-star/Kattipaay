class_name ProductionRobot3D
extends ProductionHuman3D
## The licensed skinned robot is visual-only. The same authoritative capsule,
## chalk contact driver, phase permissions and physical score remain in use.
const ROBOT_ASSET := "res://assets/3d/production/robot.glb"
func _asset_path() -> String:
	return ROBOT_ASSET
func _asset_forward_yaw() -> float:
	return 0.0
func _bone_aliases() -> Dictionary:
	return {
		"hips":["pelvis","hips","hip","root"],
		"spine":["spine","spine.001","spine.002","chest","torso"],
		"head":["head","neck.001","neck"],
		"leftarm":["upper_arm.L","upperarm.L","arm.L","LeftArm"],
		"leftforearm":["forearm.L","lower_arm.L","LeftForeArm"],
		"lefthand":["hand.L","LeftHand"],
		"rightarm":["upper_arm.R","upperarm.R","arm.R","RightArm"],
		"rightforearm":["forearm.R","lower_arm.R","RightForeArm"],
		"righthand":["hand.R","RightHand"],
		"leftupleg":["thigh.L","upper_leg.L","LeftUpLeg"],
		"leftleg":["shin.L","calf.L","lower_leg.L","LeftLeg"],
		"leftfoot":["foot.L","LeftFoot"],
		"rightupleg":["thigh.R","upper_leg.R","RightUpLeg"],
		"rightleg":["shin.R","calf.R","lower_leg.R","RightLeg"],
		"rightfoot":["foot.R","RightFoot"],
		"righthandthumb1":["thumb.01.R","thumb.001.R","f_thumb.01.R"],
		"righthandthumb2":["thumb.02.R","thumb.002.R","f_thumb.02.R"],
		"righthandthumb3":["thumb.03.R","thumb.003.R","f_thumb.03.R"],
		"righthandindex1":["f_index.01.R","index.01.R"],
		"righthandindex2":["f_index.02.R","index.02.R"],
		"righthandindex3":["f_index.03.R","index.03.R"],
		"righthandmiddle1":["f_middle.01.R","middle.01.R"],
		"righthandmiddle2":["f_middle.02.R","middle.02.R"],
		"righthandmiddle3":["f_middle.03.R","middle.03.R"]
	}
func _clip_aliases() -> Dictionary:
	return {"walk":"running_nogun"}
func _native_legs_at_speed(_speed: float) -> bool:
	return true
func _native_stride_speed() -> float:
	return 4.0
