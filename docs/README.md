# الأدلة والتوثيق

| الملف | المحتوى |
|---|---|
| `Smart-Wheelchair-3D-App-Guide-AR.pdf` | دليل عربي مصوّر (7 صفحات): الفكرة العامة، الجهات المستفيدة، معمارية النظام، المزايا، الأوامر الصوتية، الأمان، الاختبار والتشغيل، خارطة التطوير |
| `generate_app_guide_pdf.py` | سكربت توليد الدليل أعلاه (directional shaping عربي عبر `arabic-reshaper` + `python-bidi`) |
| `fonts/Amiri-*.ttf` | خط أميري المستخدم في التوليد (رخصة OFL) |

## إعادة التوليد

```bash
pip install --break-system-packages fpdf2 arabic-reshaper python-bidi
python3 docs/generate_app_guide_pdf.py
```
