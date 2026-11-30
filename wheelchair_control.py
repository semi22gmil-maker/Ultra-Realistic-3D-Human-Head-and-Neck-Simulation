"""
========================================================================================
نقطة الانطلاق الشاملة لنظام تتبع بؤبؤ العين وحركة الرأس (OpenCV Haar Cascades + Pupil Centroid)
Entry Point for OpenCV Smart Wheelchair Eye & Head Tracking Relay
========================================================================================
يمكن تشغيل هذا الملف مباشرة عبر:
    python wheelchair_control.py
أو:
    python eye_tracker.py --api http://localhost:3000/api/eye-tracking
"""

from eye_tracker import main

if __name__ == '__main__':
    main()
