content = open('C:/Users/WILDISHINE/Documents/rVisualautomation/ui/components/CenterConsole.qml', 'r', encoding='utf-8').read()
in_string = False
string_char = ''
for i, char in enumerate(content):
    if char == '"' or char == "'":
        if not in_string:
            in_string = True
            string_char = char
        elif char == string_char:
            # Check for escape
            if i > 0 and content[i-1] == '\\':
                continue
            in_string = False

if in_string:
    print('Error: Unclosed string detected')
else:
    print('Strings are balanced')
