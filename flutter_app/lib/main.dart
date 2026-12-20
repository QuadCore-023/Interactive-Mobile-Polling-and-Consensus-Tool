import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MethodChannel _impactNativeChannel = MethodChannel('com.quadcore.impact/native');
const String _kImpactFormsKey = 'impact_saved_forms_v1';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const ImpactApp());
}

// -------------------------------------------------------------
// MODELS
// -------------------------------------------------------------

enum QuestionType {
  multipleChoice,
  checkboxes,
  linearScale,
  paragraph,
}

extension QuestionTypeExtension on QuestionType {
  String get displayName {
    switch (this) {
      case QuestionType.multipleChoice:
        return 'Multiple Choice';
      case QuestionType.checkboxes:
        return 'Checkboxes';
      case QuestionType.linearScale:
        return 'Linear Scale (1-5)';
      case QuestionType.paragraph:
        return 'Paragraph';
    }
  }

  IconData get icon {
    switch (this) {
      case QuestionType.multipleChoice:
        return Icons.radio_button_checked;
      case QuestionType.checkboxes:
        return Icons.check_box;
      case QuestionType.linearScale:
        return Icons.linear_scale;
      case QuestionType.paragraph:
        return Icons.short_text;
    }
  }
}

class FormQuestion {
  String id;
  String title;
  QuestionType type;
  List<String> options;
  int scaleMin;
  int scaleMax;
  String scaleMinLabel;
  String scaleMaxLabel;
  bool isRequired;

  FormQuestion({
    required this.id,
    required this.title,
    required this.type,
    List<String>? options,
    this.scaleMin = 1,
    this.scaleMax = 5,
    this.scaleMinLabel = 'Poor',
    this.scaleMaxLabel = 'Excellent',
    this.isRequired = true,
  }) : options = options ?? [];

  FormQuestion copyWith({
    String? id,
    String? title,
    QuestionType? type,
    List<String>? options,
    int? scaleMin,
    int? scaleMax,
    String? scaleMinLabel,
    String? scaleMaxLabel,
    bool? isRequired,
  }) {
    return FormQuestion(
      id: id ?? this.id,
      title: title ?? this.title,
      type: type ?? this.type,
      options: options != null ? List.from(options) : List.from(this.options),
      scaleMin: scaleMin ?? this.scaleMin,
      scaleMax: scaleMax ?? this.scaleMax,
      scaleMinLabel: scaleMinLabel ?? this.scaleMinLabel,
      scaleMaxLabel: scaleMaxLabel ?? this.scaleMaxLabel,
      isRequired: isRequired ?? this.isRequired,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'type': type.name,
        'options': options,
        'scaleMin': scaleMin,
        'scaleMax': scaleMax,
        'scaleMinLabel': scaleMinLabel,
        'scaleMaxLabel': scaleMaxLabel,
        'isRequired': isRequired,
      };

  factory FormQuestion.fromJson(Map<String, dynamic> json) => FormQuestion(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        type: QuestionType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => QuestionType.multipleChoice,
        ),
        options: (json['options'] as List? ?? []).map((e) => e.toString()).toList(),
        scaleMin: (json['scaleMin'] as num?)?.toInt() ?? 1,
        scaleMax: (json['scaleMax'] as num?)?.toInt() ?? 5,
        scaleMinLabel: json['scaleMinLabel']?.toString() ?? 'Poor',
        scaleMaxLabel: json['scaleMaxLabel']?.toString() ?? 'Excellent',
        isRequired: json['isRequired'] as bool? ?? true,
      );
}

class FormResponse {
  final String id;
  final DateTime submittedAt;
  final String respondentName;
  final Map<String, dynamic> answers; // questionId -> dynamic answer (int, String, List<String>)

  FormResponse({
    required this.id,
    required this.submittedAt,
    required this.respondentName,
    required this.answers,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'submittedAt': submittedAt.toIso8601String(),
        'respondentName': respondentName,
        'answers': answers,
      };

  factory FormResponse.fromJson(Map<String, dynamic> json) => FormResponse(
        id: json['id']?.toString() ?? '',
        submittedAt: DateTime.tryParse(json['submittedAt']?.toString() ?? '') ?? DateTime.now(),
        respondentName: json['respondentName']?.toString() ?? 'Anonymous',
        answers: Map<String, dynamic>.from(json['answers'] as Map? ?? {}),
      );
}

class FormModel {
  String id;
  String title;
  String description;
  DateTime createdAt;
  bool isAcceptingResponses;
  Color headerColor;
  List<FormQuestion> questions;
  List<FormResponse> responses;

  FormModel({
    required this.id,
    required this.title,
    required this.description,
    required this.createdAt,
    this.isAcceptingResponses = true,
    this.headerColor = const Color(0xFF673AB7), // Google Forms Purple
    List<FormQuestion>? questions,
    List<FormResponse>? responses,
  })  : questions = questions ?? [],
        responses = responses ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'createdAt': createdAt.toIso8601String(),
        'isAcceptingResponses': isAcceptingResponses,
        'headerColor': headerColor.toARGB32(),
        'questions': questions.map((q) => q.toJson()).toList(),
        'responses': responses.map((r) => r.toJson()).toList(),
      };

  factory FormModel.fromJson(Map<String, dynamic> json) => FormModel(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
        isAcceptingResponses: json['isAcceptingResponses'] as bool? ?? true,
        headerColor: Color((json['headerColor'] as num?)?.toInt() ?? 0xFF673AB7),
        questions: (json['questions'] as List? ?? [])
            .map((e) => FormQuestion.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        responses: (json['responses'] as List? ?? [])
            .map((e) => FormResponse.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

// -------------------------------------------------------------
// APP ROOT & THEME
// -------------------------------------------------------------

class ImpactApp extends StatelessWidget {
  const ImpactApp({super.key});

  @override
  Widget build(BuildContext context) {
    const primaryPurple = Color(0xFF673AB7); // Classic Google Forms Purple
    const secondaryIndigo = Color(0xFF512DA8);
    const surfaceLilac = Color(0xFFF7F5FA);

    return MaterialApp(
      title: 'IMPACT',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primaryPurple,
          primary: primaryPurple,
          secondary: secondaryIndigo,
          surface: surfaceLilac,
        ),
        scaffoldBackgroundColor: surfaceLilac,
        cardTheme: CardThemeData(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFFE0DCE6), width: 1),
          ),
          color: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF2C2438),
          elevation: 0.5,
          centerTitle: false,
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: primaryPurple,
          foregroundColor: Colors.white,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

// -------------------------------------------------------------
// SCREEN 1: HOME SCREEN (FORMS DASHBOARD)
// -------------------------------------------------------------

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final List<FormModel> _forms = [];
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter = 'All'; // 'All', 'Active', 'With Responses'

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadForms();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  Future<void> _loadForms() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kImpactFormsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        final loaded = decoded
            .map((e) => FormModel.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        if (mounted) {
          setState(() {
            _forms
              ..clear()
              ..addAll(loaded);
          });
          return;
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _forms.clear();
        _seedInitialForms();
      });
      await _saveForms();
    }
  }

  Future<void> _saveForms() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_forms.map((f) => f.toJson()).toList());
      await prefs.setString(_kImpactFormsKey, encoded);
    } catch (_) {}
  }

  Future<void> _shareApk() async {
    try {
      await _impactNativeChannel.invokeMethod('shareApk');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Share APK is available on Android devices ($e)')),
      );
    }
  }

  void _seedInitialForms() {
    // Seed Form 1: Customer Feedback Survey (with pre-loaded responses)
    final q1 = FormQuestion(
      id: 'q1',
      title: 'Overall satisfaction with our support experience?',
      type: QuestionType.linearScale,
      scaleMin: 1,
      scaleMax: 5,
      scaleMinLabel: 'Very Dissatisfied',
      scaleMaxLabel: 'Very Satisfied',
      isRequired: true,
    );

    final q2 = FormQuestion(
      id: 'q2',
      title: 'Which communication channel did you use today?',
      type: QuestionType.multipleChoice,
      options: ['Mobile App Chat', 'Email Support', 'Direct Phone Call', 'Self-Service Portal'],
      isRequired: true,
    );

    final q3 = FormQuestion(
      id: 'q3',
      title: 'What aspects were you most satisfied with?',
      type: QuestionType.checkboxes,
      options: ['Response Speed', 'Friendly Staff', 'Issue Solved on 1st Contact', 'Clear Instructions'],
      isRequired: false,
    );

    final q4 = FormQuestion(
      id: 'q4',
      title: 'Any additional recommendations for our team?',
      type: QuestionType.paragraph,
      isRequired: false,
    );

    final form1 = FormModel(
      id: 'form_1',
      title: 'Customer Experience & Support Feedback',
      description: 'Help us measure support quality, response times, and overall satisfaction.',
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
      headerColor: const Color(0xFF673AB7),
      questions: [q1, q2, q3, q4],
      responses: [
        FormResponse(
          id: 'resp_1',
          submittedAt: DateTime.now().subtract(const Duration(hours: 18)),
          respondentName: 'Respondent #101',
          answers: {
            'q1': 5,
            'q2': 'Mobile App Chat',
            'q3': ['Response Speed', 'Friendly Staff'],
            'q4': 'Great help! The agent answered within 2 minutes and resolved my ticket.',
          },
        ),
        FormResponse(
          id: 'resp_2',
          submittedAt: DateTime.now().subtract(const Duration(hours: 10)),
          respondentName: 'Respondent #102',
          answers: {
            'q1': 4,
            'q2': 'Email Support',
            'q3': ['Issue Solved on 1st Contact', 'Clear Instructions'],
            'q4': 'Good service overall, would appreciate an automated receipt.',
          },
        ),
        FormResponse(
          id: 'resp_3',
          submittedAt: DateTime.now().subtract(const Duration(hours: 2)),
          respondentName: 'Respondent #103',
          answers: {
            'q1': 5,
            'q2': 'Mobile App Chat',
            'q3': ['Response Speed', 'Issue Solved on 1st Contact'],
            'q4': 'Super smooth experience on Android!',
          },
        ),
      ],
    );

    // Seed Form 2: Event Registration & Attendance Poll (0 responses for clean empty state testing)
    final form2 = FormModel(
      id: 'form_2',
      title: 'Tech Conference 2026: Workshop Registration',
      description: 'Sign up for technical breakout tracks and workshop materials.',
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      headerColor: const Color(0xFF00796B), // Teal
      questions: [
        FormQuestion(
          id: 'f2_q1',
          title: 'Which technical track do you plan to attend?',
          type: QuestionType.multipleChoice,
          options: ['Mobile App Development with Flutter', 'AI & Machine Learning in Cloud', 'Cybersecurity Best Practices'],
          isRequired: true,
        ),
        FormQuestion(
          id: 'f2_q2',
          title: 'What is your current experience level?',
          type: QuestionType.linearScale,
          scaleMin: 1,
          scaleMax: 5,
          scaleMinLabel: 'Beginner',
          scaleMaxLabel: 'Advanced',
          isRequired: true,
        ),
        FormQuestion(
          id: 'f2_q3',
          title: 'Topics you want to see covered in depth:',
          type: QuestionType.paragraph,
          isRequired: false,
        ),
      ],
      responses: [],
    );

    _forms.addAll([form1, form2]);
  }

  int get _totalResponses => _forms.fold(0, (sum, f) => sum + f.responses.length);

  List<FormModel> get _filteredForms {
    return _forms.where((f) {
      final matchesSearch = f.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          f.description.toLowerCase().contains(_searchQuery.toLowerCase());
      if (!matchesSearch) return false;

      if (_selectedFilter == 'Active') return f.isAcceptingResponses;
      if (_selectedFilter == 'With Responses') return f.responses.isNotEmpty;
      return true;
    }).toList();
  }

  void _navigateToBuilder([FormModel? existingForm]) async {
    final result = await Navigator.push<FormModel>(
      context,
      MaterialPageRoute(
        builder: (context) => FormBuilderScreen(form: existingForm),
      ),
    );

    if (result != null) {
      if (!mounted) return;
      setState(() {
        if (existingForm != null) {
          final idx = _forms.indexWhere((f) => f.id == existingForm.id);
          if (idx != -1) _forms[idx] = result;
        } else {
          _forms.insert(0, result);
        }
      });
      await _saveForms();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(existingForm != null ? 'Form updated successfully' : 'Form created successfully'),
          backgroundColor: const Color(0xFF673AB7),
        ),
      );
    }
  }

  void _navigateToAnswer(FormModel form) async {
    final result = await Navigator.push<FormResponse>(
      context,
      MaterialPageRoute(
        builder: (context) => AnswerFormScreen(form: form),
      ),
    );

    if (result != null) {
      if (!mounted) return;
      setState(() {
        form.responses.add(result);
      });
      await _saveForms();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Response submitted and recorded!'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  void _navigateToResponses(FormModel form) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FormResponsesScreen(
          form: form,
          onResponsesUpdated: () {
            setState(() {});
            _saveForms();
          },
        ),
      ),
    );
  }

  void _deleteForm(FormModel form) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Form?'),
        content: Text('Are you sure you want to delete "${form.title}" and all its ${form.responses.length} responses?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _forms.removeWhere((f) => f.id == form.id);
              });
              _saveForms();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Form deleted')),
              );
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredForms;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF673AB7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.assignment_outlined, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'IMPACT',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: -0.3),
                ),
                Text(
                  'Interactive Mobile Polling & Consensus Tool',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Share IMPACT APK',
            icon: const Icon(Icons.share_outlined),
            onPressed: _shareApk,
          ),
          IconButton(
            tooltip: 'About IMPACT',
            icon: const Icon(Icons.info_outline),
            onPressed: () {
              showAboutDialog(
                context: context,
                applicationName: 'IMPACT',
                applicationVersion: '1.0 (Flutter)',
                applicationLegalese: 'Crafted by QuadCore • Interactive Mobile Polling And Consensus Tool',
                children: const [
                  SizedBox(height: 10),
                  Text('A standalone offline polling and form platform with persistent local storage, live analytics, multiple question types, and Android CSV export.'),
                ],
              );
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _navigateToBuilder(),
        icon: const Icon(Icons.add),
        label: const Text('Create Form', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          // Top Summary Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: Colors.white,
            child: Column(
              children: [
                // Stats Row
                Row(
                  children: [
                    _buildStatCard('Total Forms', '${_forms.length}', Icons.description_outlined, const Color(0xFF673AB7)),
                    const SizedBox(width: 12),
                    _buildStatCard('Responses', '$_totalResponses', Icons.poll_outlined, const Color(0xFF00796B)),
                    const SizedBox(width: 12),
                    _buildStatCard('Active', '${_forms.where((f) => f.isAcceptingResponses).length}', Icons.check_circle_outline, Colors.orange.shade800),
                  ],
                ),
                const SizedBox(height: 12),
                // Search Input
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Search forms by title or description...',
                    hintStyle: const TextStyle(fontSize: 13, color: Colors.grey),
                    prefixIcon: const Icon(Icons.search, size: 20, color: Colors.grey),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                    filled: true,
                    fillColor: const Color(0xFFF7F5FA),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFE0DCE6)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFE0DCE6)),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Filter Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['All', 'Active', 'With Responses'].map((filter) {
                      final isSelected = _selectedFilter == filter;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          selected: isSelected,
                          label: Text(filter, style: TextStyle(fontSize: 12, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                          selectedColor: const Color(0xFFEDE7F6),
                          checkmarkColor: const Color(0xFF673AB7),
                          labelStyle: TextStyle(
                            color: isSelected ? const Color(0xFF673AB7) : Colors.black87,
                          ),
                          onSelected: (val) => setState(() => _selectedFilter = filter),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),

          // Forms List / Empty State
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.assignment_late_outlined, size: 64, color: Colors.grey.shade400),
                          const SizedBox(height: 16),
                          Text(
                            _searchQuery.isEmpty ? 'No forms yet' : 'No matching forms found',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.black87),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _searchQuery.isEmpty
                                ? 'Tap the "Create Form" button below to design your first Google Forms style questionnaire.'
                                : 'Try searching with a different keyword or resetting filters.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 13, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final form = filtered[index];
                      return _buildFormCard(form);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 4),
                Text(label, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _buildFormCard(FormModel form) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Accent Stripe
          Container(
            height: 6,
            color: form.headerColor,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title and Popup menu
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        form.title,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF2C2438)),
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert, size: 20, color: Colors.grey),
                      onSelected: (val) {
                        if (val == 'edit') _navigateToBuilder(form);
                        if (val == 'responses') _navigateToResponses(form);
                        if (val == 'answer') _navigateToAnswer(form);
                        if (val == 'delete') _deleteForm(form);
                      },
                      itemBuilder: (ctx) => [
                        const PopupMenuItem(
                          value: 'answer',
                          child: Row(
                            children: [
                              Icon(Icons.edit_note, size: 18, color: Color(0xFF673AB7)),
                              SizedBox(width: 10),
                              Text('Answer Form'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'responses',
                          child: Row(
                            children: [
                              Icon(Icons.bar_chart, size: 18, color: Colors.green),
                              SizedBox(width: 10),
                              Text('View Responses & Analytics'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [
                              Icon(Icons.edit, size: 18, color: Colors.blue),
                              SizedBox(width: 10),
                              Text('Edit Questions'),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline, size: 18, color: Colors.red),
                              SizedBox(width: 10),
                              Text('Delete Form', style: TextStyle(color: Colors.red)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                if (form.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    form.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: Colors.black54),
                  ),
                ],

                const SizedBox(height: 12),

                // Metadata Badges Row
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDE7F6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${form.questions.length} Questions',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF673AB7)),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: form.responses.isNotEmpty ? const Color(0xFFE0F2F1) : const Color(0xFFF5F5F5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${form.responses.length} Responses',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: form.responses.isNotEmpty ? const Color(0xFF00796B) : Colors.grey.shade600,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: form.isAcceptingResponses ? Colors.green.shade50 : Colors.red.shade50,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        form.isAcceptingResponses ? 'Accepting Responses' : 'Closed',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: form.isAcceptingResponses ? Colors.green.shade800 : Colors.red.shade800,
                        ),
                      ),
                    ),
                  ],
                ),

                const Divider(height: 20, color: Color(0xFFF0EDF5)),

                // Bottom Action Buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        side: const BorderSide(color: Color(0xFF673AB7)),
                        foregroundColor: const Color(0xFF673AB7),
                      ),
                      onPressed: () => _navigateToAnswer(form),
                      icon: const Icon(Icons.rate_review_outlined, size: 16),
                      label: const Text('Answer'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: const Color(0xFF673AB7),
                      ),
                      onPressed: () => _navigateToResponses(form),
                      icon: const Icon(Icons.analytics_outlined, size: 16),
                      label: const Text('Responses'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------
// SCREEN 2: FULL-SCREEN FORM BUILDER
// -------------------------------------------------------------

class FormBuilderScreen extends StatefulWidget {
  final FormModel? form;

  const FormBuilderScreen({super.key, this.form});

  @override
  State<FormBuilderScreen> createState() => _FormBuilderScreenState();
}

class _FormBuilderScreenState extends State<FormBuilderScreen> {
  late TextEditingController _titleCtrl;
  late TextEditingController _descCtrl;
  late Color _headerColor;
  late bool _isAccepting;
  List<FormQuestion> _questions = [];

  final List<Color> _colorOptions = const [
    Color(0xFF673AB7), // Purple
    Color(0xFF00796B), // Teal
    Color(0xFF1E88E5), // Blue
    Color(0xFFE65100), // Orange
    Color(0xFFC2185B), // Pink
  ];

  @override
  void initState() {
    super.initState();
    final f = widget.form;
    _titleCtrl = TextEditingController(text: f?.title ?? '');
    _descCtrl = TextEditingController(text: f?.description ?? '');
    _headerColor = f?.headerColor ?? const Color(0xFF673AB7);
    _isAccepting = f?.isAcceptingResponses ?? true;

    if (f != null) {
      _questions = f.questions.map((q) => q.copyWith()).toList();
    } else {
      // Default initial question
      _questions.add(
        FormQuestion(
          id: 'q_${DateTime.now().millisecondsSinceEpoch}',
          title: 'Untitled Question',
          type: QuestionType.multipleChoice,
          options: ['Option 1'],
          isRequired: true,
        ),
      );
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _addQuestion() {
    setState(() {
      _questions.add(
        FormQuestion(
          id: 'q_${DateTime.now().millisecondsSinceEpoch}',
          title: '',
          type: QuestionType.multipleChoice,
          options: ['Option 1'],
          isRequired: true,
        ),
      );
    });
  }

  void _duplicateQuestion(int index) {
    final original = _questions[index];
    setState(() {
      _questions.insert(
        index + 1,
        original.copyWith(
          id: 'q_${DateTime.now().millisecondsSinceEpoch}',
          title: '${original.title} (Copy)',
        ),
      );
    });
  }

  void _deleteQuestion(int index) {
    if (_questions.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A form must contain at least one question.')),
      );
      return;
    }
    setState(() {
      _questions.removeAt(index);
    });
  }

  void _loadTemplate() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Choose Question Template', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.star_rate, color: Colors.orange),
              title: const Text('Customer Satisfaction (CSAT)'),
              subtitle: const Text('Linear scale 1-5, channel choice, and text feedback'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() {
                  _questions = [
                    FormQuestion(
                      id: 't_csat_1',
                      title: 'How satisfied are you with our overall service?',
                      type: QuestionType.linearScale,
                      scaleMin: 1,
                      scaleMax: 5,
                      scaleMinLabel: 'Very Dissatisfied',
                      scaleMaxLabel: 'Very Satisfied',
                      isRequired: true,
                    ),
                    FormQuestion(
                      id: 't_csat_2',
                      title: 'Would you recommend us to a friend or colleague?',
                      type: QuestionType.multipleChoice,
                      options: ['Definitely Yes', 'Probably Yes', 'Not Sure', 'No'],
                      isRequired: true,
                    ),
                    FormQuestion(
                      id: 't_csat_3',
                      title: 'What could we improve?',
                      type: QuestionType.paragraph,
                      isRequired: false,
                    ),
                  ];
                });
              },
            ),
            ListTile(
              leading: const Icon(Icons.event, color: Color(0xFF673AB7)),
              title: const Text('Event Feedback Survey'),
              subtitle: const Text('Speaker rating, venue feedback, and future topics'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() {
                  _questions = [
                    FormQuestion(
                      id: 't_event_1',
                      title: 'Relevance and quality of topics presented?',
                      type: QuestionType.linearScale,
                      scaleMin: 1,
                      scaleMax: 5,
                      scaleMinLabel: 'Poor',
                      scaleMaxLabel: 'Outstanding',
                      isRequired: true,
                    ),
                    FormQuestion(
                      id: 't_event_2',
                      title: 'Which workshop sessions did you attend?',
                      type: QuestionType.checkboxes,
                      options: ['Opening Keynote', 'Morning Workshop Track', 'Afternoon Hands-On Lab', 'Panel Q&A'],
                      isRequired: true,
                    ),
                    FormQuestion(
                      id: 't_event_3',
                      title: 'Suggestions for future event topics:',
                      type: QuestionType.paragraph,
                      isRequired: false,
                    ),
                  ];
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  void _saveForm() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a form title.')),
      );
      return;
    }

    for (int i = 0; i < _questions.length; i++) {
      if (_questions[i].title.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Question #${i + 1} cannot have an empty title.')),
        );
        return;
      }
    }

    final formToReturn = FormModel(
      id: widget.form?.id ?? 'form_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      description: _descCtrl.text.trim(),
      createdAt: widget.form?.createdAt ?? DateTime.now(),
      isAcceptingResponses: _isAccepting,
      headerColor: _headerColor,
      questions: _questions,
      responses: widget.form?.responses ?? [],
    );

    Navigator.pop(context, formToReturn);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.form == null ? 'Create Form' : 'Edit Form', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        actions: [
          TextButton.icon(
            onPressed: _loadTemplate,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('Templates'),
          ),
          const SizedBox(width: 4),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _headerColor,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: _saveForm,
            child: const Text('Save Form'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, -2)),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: _headerColor),
                  foregroundColor: _headerColor,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: _addQuestion,
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('Add Question', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Header Card
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(height: 10, color: _headerColor),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _titleCtrl,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                        decoration: const InputDecoration(
                          hintText: 'Form Title',
                          hintStyle: TextStyle(color: Colors.grey),
                          border: UnderlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _descCtrl,
                        maxLines: 3,
                        minLines: 1,
                        style: const TextStyle(fontSize: 13.5),
                        decoration: const InputDecoration(
                          hintText: 'Form description or instructions for respondents...',
                          hintStyle: TextStyle(color: Colors.grey),
                          border: UnderlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Theme Color Picker
                      Row(
                        children: [
                          const Text('Theme Color: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                          const SizedBox(width: 8),
                          ..._colorOptions.map((c) {
                            final isSelected = _headerColor == c;
                            return GestureDetector(
                              onTap: () => setState(() => _headerColor = c),
                              child: Container(
                                margin: const EdgeInsets.only(right: 8),
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: c,
                                  shape: BoxShape.circle,
                                  border: isSelected ? Border.all(color: Colors.black87, width: 2) : null,
                                ),
                                child: isSelected ? const Icon(Icons.check, size: 14, color: Colors.white) : null,
                              ),
                            );
                          }),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Questions List
          ...List.generate(_questions.length, (index) {
            return _buildQuestionCard(index);
          }),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildQuestionCard(int index) {
    final q = _questions[index];

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: _headerColor, width: 4)),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Question Title & Type Row
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    initialValue: q.title,
                    onChanged: (val) => q.title = val,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                    decoration: InputDecoration(
                      labelText: 'Question #${index + 1}',
                      hintText: 'Enter question text...',
                      border: const UnderlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<QuestionType>(
                    value: q.type,
                    isDense: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    items: QuestionType.values.map((type) {
                      return DropdownMenuItem(
                        value: type,
                        child: Row(
                          children: [
                            Icon(type.icon, size: 16, color: _headerColor),
                            const SizedBox(width: 6),
                            Text(type.displayName, style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() {
                          q.type = val;
                          if ((val == QuestionType.multipleChoice || val == QuestionType.checkboxes) && q.options.isEmpty) {
                            q.options = ['Option 1'];
                          }
                        });
                      }
                    },
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Question Type Body
            if (q.type == QuestionType.multipleChoice || q.type == QuestionType.checkboxes) ...[
              ...List.generate(q.options.length, (optIdx) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Icon(
                        q.type == QuestionType.multipleChoice ? Icons.radio_button_unchecked : Icons.check_box_outline_blank,
                        size: 18,
                        color: Colors.grey,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          initialValue: q.options[optIdx],
                          onChanged: (v) => q.options[optIdx] = v,
                          style: const TextStyle(fontSize: 13.5),
                          decoration: InputDecoration(
                            hintText: 'Option ${optIdx + 1}',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 4),
                          ),
                        ),
                      ),
                      if (q.options.length > 1)
                        IconButton(
                          icon: const Icon(Icons.close, size: 16, color: Colors.grey),
                          onPressed: () {
                            setState(() => q.options.removeAt(optIdx));
                          },
                        ),
                    ],
                  ),
                );
              }),
              TextButton.icon(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: () {
                  setState(() => q.options.add('Option ${q.options.length + 1}'));
                },
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add option', style: TextStyle(fontSize: 12.5)),
              ),
            ] else if (q.type == QuestionType.linearScale) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9F8FC),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: List.generate(5, (i) {
                        return Column(
                          children: [
                            Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            const SizedBox(height: 4),
                            const Icon(Icons.circle_outlined, size: 20, color: Colors.grey),
                          ],
                        );
                      }),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue: q.scaleMinLabel,
                            onChanged: (v) => q.scaleMinLabel = v,
                            style: const TextStyle(fontSize: 12),
                            decoration: const InputDecoration(labelText: 'Min label (1)', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: TextFormField(
                            initialValue: q.scaleMaxLabel,
                            onChanged: (v) => q.scaleMaxLabel = v,
                            style: const TextStyle(fontSize: 12),
                            decoration: const InputDecoration(labelText: 'Max label (5)', isDense: true),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ] else if (q.type == QuestionType.paragraph) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9F8FC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: const Text('Long-answer text field (respondent input area)', style: TextStyle(fontSize: 12.5, color: Colors.grey)),
              ),
            ],

            const Divider(height: 24),

            // Card Bottom Actions
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Duplicate Question',
                  icon: const Icon(Icons.content_copy, size: 18, color: Colors.grey),
                  onPressed: () => _duplicateQuestion(index),
                ),
                IconButton(
                  tooltip: 'Delete Question',
                  icon: const Icon(Icons.delete_outline, size: 18, color: Colors.grey),
                  onPressed: () => _deleteQuestion(index),
                ),
                const SizedBox(width: 8),
                Container(width: 1, height: 24, color: Colors.grey.shade300),
                const SizedBox(width: 12),
                const Text('Required', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                const SizedBox(width: 4),
                Switch(
                  value: q.isRequired,
                  activeColor: _headerColor,
                  onChanged: (val) => setState(() => q.isRequired = val),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------
// SCREEN 3: FORM ANSWERING SCREEN
// -------------------------------------------------------------

class AnswerFormScreen extends StatefulWidget {
  final FormModel form;

  const AnswerFormScreen({super.key, required this.form});

  @override
  State<AnswerFormScreen> createState() => _AnswerFormScreenState();
}

class _AnswerFormScreenState extends State<AnswerFormScreen> {
  final Map<String, dynamic> _answers = {};
  bool _agreedToPrivacy = false;
  final TextEditingController _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    // Validate Privacy
    if (!_agreedToPrivacy) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please agree to the Data Privacy & Submission statement.')),
      );
      return;
    }

    // Validate Required Questions
    for (int i = 0; i < widget.form.questions.length; i++) {
      final q = widget.form.questions[i];
      if (q.isRequired) {
        final ans = _answers[q.id];
        bool isEmpty = false;
        if (ans == null) isEmpty = true;
        if (ans is String && ans.trim().isEmpty) isEmpty = true;
        if (ans is List && ans.isEmpty) isEmpty = true;

        if (isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Question #${i + 1} is required.')),
          );
          return;
        }
      }
    }

    final response = FormResponse(
      id: 'resp_${DateTime.now().millisecondsSinceEpoch}',
      submittedAt: DateTime.now(),
      respondentName: _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Anonymous Respondent',
      answers: Map.from(_answers),
    );

    // Show Confirmation Dialog
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.check_circle_outline, color: widget.form.headerColor, size: 54),
        title: const Text('Response Recorded!'),
        content: const Text(
          'Thank you! Your feedback has been saved and included in the form statistics.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: widget.form.headerColor),
            onPressed: () {
              Navigator.pop(ctx); // Close dialog
              Navigator.pop(context, response); // Return response to parent
            },
            child: const Text('Back to Forms'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final form = widget.form;

    return Scaffold(
      appBar: AppBar(
        title: Text(form.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Header Card
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(height: 10, color: form.headerColor),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(form.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                      if (form.description.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(form.description, style: const TextStyle(fontSize: 13.5, color: Colors.black87)),
                      ],
                      const Divider(height: 24),
                      const Text('* Indicates required question', style: TextStyle(fontSize: 12, color: Colors.red)),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Optional Name input
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Your Name / Identifier (Optional)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameCtrl,
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: 'e.g. Juan Dela Cruz (leave blank for anonymous)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Render Questions
          ...List.generate(form.questions.length, (idx) {
            final q = form.questions[idx];
            return _buildAnswerQuestionCard(idx, q);
          }),

          const SizedBox(height: 12),

          // Privacy Consent Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.shield_outlined, color: form.headerColor, size: 20),
                      const SizedBox(width: 8),
                      const Text('Data Privacy Notice (RA 10173)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Responses collected in this form will be processed strictly for analytical feedback and reporting. Your personal privacy is respected.',
                    style: TextStyle(fontSize: 12, color: Colors.black87),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    activeColor: form.headerColor,
                    value: _agreedToPrivacy,
                    title: const Text(
                      'I have read and agree to submit my responses honestly *',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    onChanged: (val) => setState(() => _agreedToPrivacy = val ?? false),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Submit Button
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: form.headerColor,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: _submit,
            icon: const Icon(Icons.send_outlined),
            label: const Text('Submit Response', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          ),

          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _buildAnswerQuestionCard(int idx, FormQuestion q) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Question Title
            RichText(
              text: TextSpan(
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF2C2438)),
                children: [
                  TextSpan(text: '${idx + 1}. ${q.title}'),
                  if (q.isRequired)
                    const TextSpan(text: ' *', style: TextStyle(color: Colors.red)),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Answers according to type
            if (q.type == QuestionType.multipleChoice) ...[
              ...q.options.map((opt) {
                return RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  activeColor: widget.form.headerColor,
                  title: Text(opt, style: const TextStyle(fontSize: 13.5)),
                  value: opt,
                  groupValue: _answers[q.id] as String?,
                  onChanged: (v) => setState(() => _answers[q.id] = v),
                );
              }),
            ] else if (q.type == QuestionType.checkboxes) ...[
              ...q.options.map((opt) {
                final currentList = (_answers[q.id] as List<String>?) ?? [];
                final isChecked = currentList.contains(opt);

                return CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  activeColor: widget.form.headerColor,
                  title: Text(opt, style: const TextStyle(fontSize: 13.5)),
                  value: isChecked,
                  onChanged: (checked) {
                    setState(() {
                      final updated = List<String>.from(currentList);
                      if (checked == true) {
                        updated.add(opt);
                      } else {
                        updated.remove(opt);
                      }
                      _answers[q.id] = updated;
                    });
                  },
                );
              }),
            ] else if (q.type == QuestionType.linearScale) ...[
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(q.scaleMinLabel, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                        Text(q.scaleMaxLabel, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: List.generate(5, (i) {
                        final val = i + 1;
                        final isSelected = (_answers[q.id] as int?) == val;
                        return GestureDetector(
                          onTap: () => setState(() => _answers[q.id] = val),
                          child: Column(
                            children: [
                              Text('$val', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isSelected ? widget.form.headerColor : Colors.white,
                                  border: Border.all(
                                    color: isSelected ? widget.form.headerColor : Colors.grey.shade400,
                                    width: 1.5,
                                  ),
                                ),
                                child: Center(
                                  child: isSelected
                                      ? const Icon(Icons.check, size: 18, color: Colors.white)
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              ),
            ] else if (q.type == QuestionType.paragraph) ...[
              TextFormField(
                maxLines: 3,
                style: const TextStyle(fontSize: 13.5),
                onChanged: (val) => _answers[q.id] = val,
                decoration: const InputDecoration(
                  hintText: 'Type your answer here...',
                  hintStyle: TextStyle(color: Colors.grey, fontSize: 13),
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.all(12),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------
// SCREEN 4: RESPONSES & ANALYTICS DASHBOARD
// -------------------------------------------------------------

class FormResponsesScreen extends StatefulWidget {
  final FormModel form;
  final VoidCallback onResponsesUpdated;

  const FormResponsesScreen({
    super.key,
    required this.form,
    required this.onResponsesUpdated,
  });

  @override
  State<FormResponsesScreen> createState() => _FormResponsesScreenState();
}

class _FormResponsesScreenState extends State<FormResponsesScreen> {
  void _toggleAccepting(bool val) {
    setState(() {
      widget.form.isAcceptingResponses = val;
    });
    widget.onResponsesUpdated();
  }

  Future<void> _exportToCsv() async {
    if (widget.form.responses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot export: No responses recorded yet.')),
      );
      return;
    }

    try {
      final buffer = StringBuffer();

      // CSV Header Row
      final headers = ['Response ID', 'Timestamp', 'Respondent Name'];
      for (final q in widget.form.questions) {
        headers.add('"${q.title.replaceAll('"', '""')}"');
      }
      buffer.writeln(headers.join(','));

      // CSV Data Rows
      for (final resp in widget.form.responses) {
        final row = [
          resp.id,
          resp.submittedAt.toIso8601String(),
          '"${resp.respondentName.replaceAll('"', '""')}"',
        ];

        for (final q in widget.form.questions) {
          final ans = resp.answers[q.id];
          if (ans == null) {
            row.add('""');
          } else if (ans is List) {
            row.add('"${ans.join('; ').replaceAll('"', '""')}"');
          } else {
            row.add('"${ans.toString().replaceAll('"', '""')}"');
          }
        }
        buffer.writeln(row.join(','));
      }

      final fileName = 'IMPACT_Responses_${widget.form.id}_${DateTime.now().millisecondsSinceEpoch}.csv';
      final csvText = buffer.toString();

      if (Platform.isAndroid) {
        await _impactNativeChannel.invokeMethod('shareCsv', {
          'fileName': fileName,
          'content': csvText,
        });
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Exported ${widget.form.responses.length} rows to $fileName'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        final targetFile = File('${Directory.systemTemp.path}${Platform.pathSeparator}$fileName');
        await targetFile.writeAsString(csvText);
        if (!mounted) return;
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.table_chart, color: Colors.green, size: 48),
            title: const Text('Excel / CSV Export Ready'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Successfully exported ${widget.form.responses.length} response rows.'),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    targetFile.path,
                    style: const TextStyle(fontSize: 12, fontFamily: 'monospace', fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 10),
                const Text('You can open this file immediately in Microsoft Excel or Google Sheets.', style: TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    }
  }

  void _clearResponses() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear All Responses?'),
        content: const Text('This will delete all submitted answers for this form. This action cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                widget.form.responses.clear();
              });
              widget.onResponsesUpdated();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('All responses cleared')),
              );
            },
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final form = widget.form;
    final total = form.responses.length;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(form.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            const Text('Responses & Analytics Dashboard', style: TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Export to Excel / CSV',
            icon: const Icon(Icons.download_for_offline, color: Colors.green),
            onPressed: _exportToCsv,
          ),
          PopupMenuButton<String>(
            onSelected: (val) {
              if (val == 'clear') _clearResponses();
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'clear',
                child: Row(
                  children: [
                    Icon(Icons.delete_sweep, size: 18, color: Colors.red),
                    SizedBox(width: 8),
                    Text('Clear all responses', style: TextStyle(color: Colors.red)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Responses Counter Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$total Responses',
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Color(0xFF2C2438)),
                          ),
                          Text(
                            total == 0 ? 'No submissions yet' : 'Real-time response breakdown',
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.green.shade700,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _exportToCsv,
                        icon: const Icon(Icons.table_view, size: 16),
                        label: const Text('Export Excel'),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Accepting responses', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold)),
                      Switch(
                        value: form.isAcceptingResponses,
                        activeColor: form.headerColor,
                        onChanged: _toggleAccepting,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Question-by-Question Analytics
          if (total == 0)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Icon(Icons.hourglass_empty, size: 48, color: Colors.grey.shade400),
                    const SizedBox(height: 12),
                    const Text('0 Responses Recorded', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    const Text(
                      'Waiting for respondents to answer this form. Once responses are submitted, live percentage charts and feedback will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            ...List.generate(form.questions.length, (idx) {
              final q = form.questions[idx];
              return _buildAnalyticsCard(idx, q);
            }),
          ],

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildAnalyticsCard(int idx, FormQuestion q) {
    final form = widget.form;
    final total = form.responses.length;

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Question Title Header
            Text(
              '${idx + 1}. ${q.title}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF2C2438)),
            ),
            const SizedBox(height: 4),
            Text('${q.type.displayName} • $total responses recorded', style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
            const Divider(height: 20),

            // Question Analytics Chart
            if (q.type == QuestionType.multipleChoice || q.type == QuestionType.checkboxes) ...[
              ...q.options.map((opt) {
                int count = 0;
                for (final r in form.responses) {
                  final ans = r.answers[q.id];
                  if (ans == opt) count++;
                  if (ans is List && ans.contains(opt)) count++;
                }
                final percent = total > 0 ? (count / total) : 0.0;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(opt, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                          ),
                          Text(
                            '${(percent * 100).toStringAsFixed(0)}% ($count)',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: percent,
                          minHeight: 8,
                          backgroundColor: const Color(0xFFEDE7F6),
                          valueColor: AlwaysStoppedAnimation<Color>(form.headerColor),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ] else if (q.type == QuestionType.linearScale) ...[
              Builder(builder: (context) {
                double sum = 0;
                int countRated = 0;
                final Map<int, int> counts = {1: 0, 2: 0, 3: 0, 4: 0, 5: 0};

                for (final r in form.responses) {
                  final ans = r.answers[q.id];
                  if (ans is int && ans >= 1 && ans <= 5) {
                    sum += ans;
                    countRated++;
                    counts[ans] = (counts[ans] ?? 0) + 1;
                  }
                }
                final avg = countRated > 0 ? (sum / countRated) : 0.0;

                return Column(
                  children: [
                    // Big Average Display
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          avg.toStringAsFixed(1),
                          style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold, color: form.headerColor),
                        ),
                        const SizedBox(width: 8),
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('/ 5.0', style: TextStyle(fontSize: 14, color: Colors.grey, fontWeight: FontWeight.bold)),
                            Text('Average Score', style: TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // Rating Distribution Bars
                    ...List.generate(5, (i) {
                      final star = 5 - i;
                      final c = counts[star] ?? 0;
                      final pct = countRated > 0 ? (c / countRated) : 0.0;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 40,
                              child: Text('$star ★', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: pct,
                                  minHeight: 8,
                                  backgroundColor: const Color(0xFFEDE7F6),
                                  valueColor: AlwaysStoppedAnimation<Color>(form.headerColor),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 50,
                              child: Text(
                                '${(pct * 100).toStringAsFixed(0)}% ($c)',
                                textAlign: TextAlign.end,
                                style: const TextStyle(fontSize: 11, color: Colors.grey),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                );
              }),
            ] else if (q.type == QuestionType.paragraph) ...[
              Builder(builder: (context) {
                final textAnswers = form.responses
                    .map((r) => r.answers[q.id]?.toString().trim())
                    .where((s) => s != null && s.isNotEmpty)
                    .toList();

                if (textAnswers.isEmpty) {
                  return const Text('No written feedback submitted yet.', style: TextStyle(fontSize: 12.5, color: Colors.grey, fontStyle: FontStyle.italic));
                }

                return Column(
                  children: textAnswers.map((ans) {
                    return Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9F8FC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE8E5EE)),
                      ),
                      child: Text('"$ans"', style: const TextStyle(fontSize: 13, color: Colors.black87, fontStyle: FontStyle.italic)),
                    );
                  }).toList(),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}
