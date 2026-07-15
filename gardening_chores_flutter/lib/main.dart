import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';

void main() { runApp(const MyApp()); }

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.green), useMaterial3: true),
      home: const GardenTabsScreen(),
    );
  }
}

class GardenTabsScreen extends StatefulWidget {
  const GardenTabsScreen({super.key});
  @override
  State<GardenTabsScreen> createState() => _GardenTabsScreenState();
}

class _GardenTabsScreenState extends State<GardenTabsScreen> {
  // Ensure this IP address matches your current computer's IPv4 address!
  final String baseChoreUrl = "http://192.168.0.13:8000/chores/";
  final String basePlantUrl = "http://192.168.0.13:8000/plants/";
  
  List<dynamic> _activeChores = [];
  List<dynamic> _completedChores = [];
  List<dynamic> _plants = [];
  
  final TextEditingController _plantNameController = TextEditingController();
  String _selectedPlantType = 'General';
  File? _selectedImage;

  @override
  void initState() {
    super.initState();
    _refreshAllData();
  }

  Future<void> _refreshAllData() async {
    await _fetchChores();
    await _fetchPlants();
  }

  // 1. FETCH CHORES (And neatly sort them into Active vs Completed)
  Future<void> _fetchChores() async {
    try {
      final response = await http.get(Uri.parse(baseChoreUrl));
      if (response.statusCode == 200) {
        final List<dynamic> fetchedChores = json.decode(response.body);
        
        setState(() {
          // Filter out active chores
          _activeChores = fetchedChores.where((chore) => chore['is_completed'] != true).toList();
          // Filter out completed chores
          _completedChores = fetchedChores.where((chore) => chore['is_completed'] == true).toList();
        });
      }
    } catch (e) { debugPrint("Fetch chores error: $e"); }
  }

  // 2. FETCH PLANTS
  Future<void> _fetchPlants() async {
    try {
      final response = await http.get(Uri.parse(basePlantUrl));
      if (response.statusCode == 200) {
        setState(() {
          _plants = json.decode(response.body);
        });
      }
    } catch (e) { debugPrint("Fetch plants error: $e"); }
  }

  // 3. TAKE PHOTO
  Future<void> _takePhoto() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.camera, imageQuality: 50);
    if (pickedFile != null) {
      setState(() { _selectedImage = File(pickedFile.path); });
    }
  }

  // 4. ADD PLANT (Multipart multipart form data)
  Future<void> _addPlant() async {
    if (_plantNameController.text.isEmpty || _selectedImage == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Please enter a name and take a photo!")));
      return;
    }

    try {
      var request = http.MultipartRequest('POST', Uri.parse(basePlantUrl));
      request.fields['name'] = _plantNameController.text;
      request.fields['type'] = _selectedPlantType;
      request.files.add(await http.MultipartFile.fromPath('image', _selectedImage!.path));

      var streamedResponse = await request.send();
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200 || response.statusCode == 201) {
        _plantNameController.clear();
        setState(() { _selectedImage = null; });
        _refreshAllData(); // Backend automatically creates the real chores with real IDs!
      }
    } catch (e) { debugPrint("Upload error: $e"); }
  }

  // 5. COMPLETE A CHORE (Safely sends real ID to Python, then pulls fresh sorted updates)
  Future<void> _completeChore(int choreId) async {
    try {
      final response = await http.put(Uri.parse("$baseChoreUrl$choreId/complete"));
      if (response.statusCode == 200) {
        // Fetch the fresh, updated lists from Python server immediately
        _fetchChores();
      } else {
        debugPrint("Complete chore failed with status ${response.statusCode}");
      }
    } catch (e) {
      debugPrint("Error completing chore: $e");
    }
  }

  // 6. DELETE A PLANT
  Future<void> _deletePlant(int plantId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete plant?'),
        content: const Text('Are you sure you want to delete this plant and all its chores?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('No')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Yes')),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final response = await http.delete(Uri.parse("$basePlantUrl$plantId/"));
      if (response.statusCode == 200 || response.statusCode == 204) {
        _refreshAllData(); // Wipes everything out of both tabs instantly!
      }
    } catch (e) { debugPrint("Delete plant error: $e"); }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('🌿 Smart Photo Garden'),
          bottom: const TabBar(
            tabs: [
              Tab(text: "My Chores"),
              Tab(text: "Completed"),
              Tab(text: "My Plants")
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _plantNameController,
                      decoration: const InputDecoration(labelText: 'Plant Name', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: _selectedPlantType,
                    items: <String>['General', 'Succulent', 'Fern'].map((String val) => DropdownMenuItem(value: val, child: Text(val))).toList(),
                    onChanged: (val) { setState(() { _selectedPlantType = val!; }); },
                  ),
                  IconButton(
                    icon: Icon(Icons.camera_alt, color: _selectedImage != null ? Colors.blue : Colors.grey, size: 30),
                    onPressed: _takePhoto,
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_box, color: Colors.green, size: 36),
                    onPressed: _addPlant,
                  )
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: TabBarView(
                children: [
                  // TAB 1: ACTIVE CHORES VIEW
                  RefreshIndicator(
                    onRefresh: _fetchChores,
                    child: _activeChores.isEmpty
                        ? const Center(child: Text("No active chores! Great job! 🎉"))
                        : ListView.builder(
                            itemCount: _activeChores.length,
                            itemBuilder: (context, idx) {
                              final chore = _activeChores[idx];
                              return ListTile(
                                leading: Icon(
                                  chore['task'].toString().contains('Water') ? Icons.water_drop : Icons.eco,
                                  color: chore['task'].toString().contains('Water') ? Colors.blue : Colors.orange,
                                ),
                                title: Text(chore['task']),
                                subtitle: Text("Plant ID: ${chore['plant_id'] ?? 'N/A'} - Every ${chore['frequency_days']} days\nNext watering: ${chore['next_watering'] ?? 'N/A'}") ,
                                
                                
                                trailing: IconButton(
                                  icon: const Icon(Icons.circle_outlined),
                                  onPressed: () => _completeChore(chore['id']),
                                ),
                              );
                            },
                          ),
                  ),
                  // TAB 2: COMPLETED CHORES VIEW
// TAB 2: COMPLETED CHORES VIEW
RefreshIndicator(
  onRefresh: _fetchChores,
  child: _completedChores.isEmpty
      ? const Center(child: Text("No completed chores yet."))
      : ListView.builder(
          itemCount: _completedChores.length,
          itemBuilder: (context, idx) {
            final chore = _completedChores[idx];
            // Fetch the completed date string sent back by our Python API
            final String? completedDate = chore['completed_date'];

            return ListTile(
              leading: const Icon(Icons.check_circle, color: Colors.green),
              title: Text(
                chore['task'], 
                style: const TextStyle(decoration: TextDecoration.lineThrough, color: Colors.grey)
              ),
              // ADD THIS SUBTITLE TO SHOW THE DATE
              subtitle: Text(
                completedDate != null ? "Done on: $completedDate" : "Done",
                style: const TextStyle(color: Colors.grey, fontSize: 13),
              ),
            );
          },
        ),
),
                  // TAB 3: PLANTS VIEW
                  RefreshIndicator(
                    onRefresh: _fetchPlants,
                    child: _plants.isEmpty
                        ? const Center(child: Text("Your greenhouse is empty!"))
                        : ListView.builder(
                            itemCount: _plants.length,
                            itemBuilder: (context, idx) {
                              final plant = _plants[idx];
                              return Card(
                                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                                child: ListTile(
                                  leading: plant['image_url'] != null 
                                    ? ClipRRect(borderRadius: BorderRadius.circular(4), child: Image.network(plant['image_url'], width: 50, height: 50, fit: BoxFit.cover))
                                    : const Icon(Icons.yard),
                                  title: Text(plant['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Text("Type: ${plant['type']}"),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.delete, color: Colors.red),
                                    onPressed: () => _deletePlant(plant['id']),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}