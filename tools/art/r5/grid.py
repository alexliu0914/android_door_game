"""python grid.py out.jpg cols cell file... : contact sheet for looking at."""
import sys
from PIL import Image
out,cols,cell,files=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),sys.argv[4:]
c=Image.new('RGB',(cell*cols,cell*((len(files)+cols-1)//cols)),'white')
for i,f in enumerate(files):
    im=Image.open(f).convert('RGB'); im.thumbnail((cell,cell),Image.LANCZOS); c.paste(im,(cell*(i%cols),cell*(i//cols)))
c.save(out,quality=90)
