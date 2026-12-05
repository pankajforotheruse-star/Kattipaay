"""Anatomical mapping for the checksum-pinned 23-joint KayKit medium rig."""

CLIPS = ('Walking_Backwards','Running_Strafe_Left','Running_Strafe_Right')


def resolve_kaykit(names):
    """Use explicit source joints; never fabricate missing clavicles or fingers."""
    names = list(names)
    mapping = {key:key for key in ('hips','spine','chest','head')}
    for side, suffix in (('left','l'),('right','r')):
        for target, source in (('arm','upperarm'),('forearm','lowerarm'),
                               ('hand','wrist'),('thigh','upperleg'),
                               ('calf','lowerleg'),('foot','foot'),('toe','toes')):
            mapping[side+target] = f'{source}.{suffix}'
    for joint in mapping.values():
        if names.count(joint) != 1:
            raise ValueError(f'Expected exactly one KayKit joint: {joint}')
    return mapping
