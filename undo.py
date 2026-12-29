import json,sys
for f,o,n,_ in json.load(open('undo.json'))[sys.argv[1]]:
    s=open(f).read(); assert s.count(o)==1,(f,o,s.count(o)); open(f,'w').write(s.replace(o,n))
