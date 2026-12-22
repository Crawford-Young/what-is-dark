"""First save of a place: blender -b --factory-startup --python build/new_blend.py -- <place>.blend

A builder wipes the open file and saves it, so a new place needs a file to open first."""
import os
import sys

import bpy

bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(sys.argv[-1]))
