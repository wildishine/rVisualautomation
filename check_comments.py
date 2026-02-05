content = open('C:/Users/WILDISHINE/Documents/rVisualautomation/ui/components/CenterConsole.qml', 'r', encoding='utf-8').read()
in_comment = False
for i in range(len(content)-1):
    if content[i:i+2] == '/*':
        in_comment = True
    elif content[i:i+2] == '*/':
        in_comment = False

if in_comment:
    print('Error: Unclosed block comment detected')
else:
    print('Block comments are balanced')
