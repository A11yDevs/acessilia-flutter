import re

file_path = r"server\lib\src\screens\screen_builders.dart"

with open(file_path, 'r', encoding='utf-8') as f:
    content = f.read()

# First, add the two new cases to the switch statement
old_switch = """    switch (screenId) {
      case 'home':
        return _buildHomeScreen(queryParams);
      case 'dashboard':
        return _buildDashboardScreen(queryParams);
      case 'preferences':
        return _buildPreferencesScreen(queryParams);
      case 'materials':
        return _buildMaterialsScreen(queryParams);
      case 'login':"""

new_switch = """    switch (screenId) {
      case 'home':
        return _buildHomeScreen(queryParams);
      case 'dashboard':
        return _buildDashboardScreen(queryParams);
      case 'preferences':
        return _buildPreferencesScreen(queryParams);
      case 'materials':
        return _buildMaterialsScreen(queryParams);
      case 'material_detail':
        return _buildMaterialDetailScreen(queryParams);
      case 'tts_player':
        return _buildTtsPlayerScreen(queryParams);
      case 'login':"""

if old_switch in content:
    content = content.replace(old_switch, new_switch)
    print("Switch statement updated")
else:
    print("Switch pattern not found")

# Find the exact end of the class (before the final closing brace)
old_end = "''',\n    );\n  }\n}"

# Read the new methods from a separate file to avoid escaping issues
with open("new_methods.txt", 'r', encoding='utf-8') as f:
    new_methods = f.read()

# Find and replace the exact end
if old_end in content:
    content = content.replace(old_end, new_methods + "\n}")
    print("Replaced successfully")
else:
    print("Pattern not found")
    print(repr(content[-50:]))

with open(r"server\lib\src\screens\screen_builders.dart", 'w', encoding='utf-8') as f:
    f.write(content)

print("Done")
