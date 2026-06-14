import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class SignLanguageCameraScreen extends StatefulWidget {
  final bool isArabic;
  const SignLanguageCameraScreen({super.key, this.isArabic = true});

  @override
  State<SignLanguageCameraScreen> createState() => _SignLanguageCameraScreenState();
}

class _SignLanguageCameraScreenState extends State<SignLanguageCameraScreen> {
  CameraController? _cameraController;
  bool _isProcessing = false;
  bool _isListening = true;
  String _finalSentence = "I need help with...";
  Timer? _captureTimer;
  bool _isArabicMode = true;

  final FlutterTts _flutterTts = FlutterTts();

  @override
  void initState() {
    super.initState();
    _isArabicMode = widget.isArabic;
    _initCamera();
    _initTts();
  }

  Future<void> _initTts() async {
    await _flutterTts.setVolume(1.0);
    await _flutterTts.setSpeechRate(0.5);
    await _flutterTts.setPitch(1.0);
  }

  Future<void> _speakSentence() async {
    if (_finalSentence.isNotEmpty && _finalSentence != "I need help with...") {
      await _flutterTts.setLanguage(_isArabicMode ? "ar" : "en-US");
      await _flutterTts.speak(_finalSentence);
    }
  }

  Future<void> _saveSentenceToFirebase() async {
    if (_finalSentence.isEmpty || _finalSentence == "I need help with...") {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("مفيش جملة عشان تتحفظ!", textAlign: TextAlign.center), backgroundColor: Colors.orange),
      );
      return;
    }

    try {
      String uid = FirebaseAuth.instance.currentUser?.uid ?? "unknown_user";
      await FirebaseFirestore.instance.collection('users').doc(uid).collection('saved_sentences').add({
        'sentence': _finalSentence,
        'language': _isArabicMode ? 'Arabic' : 'English',
        'timestamp': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("✅ تم حفظ الجملة بنجاح!"), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      debugPrint("🚨 خطأ في الحفظ: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("❌ فشل الحفظ: $e"), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _initCamera() async {
    final cameras = await availableCameras();
    final frontCamera = cameras.firstWhere((camera) => camera.lensDirection == CameraLensDirection.front);

    _cameraController = CameraController(
      frontCamera, 
      // 🚀 تعلية الجودة لـ medium عشان الصورة تبقى أوضح
      ResolutionPreset.high, 
      enableAudio: false
    );
    
    await _cameraController!.initialize();

    if (mounted) {
      setState(() {});
      _captureTimer = Timer.periodic(const Duration(milliseconds: 600), (timer) {
        if (_isListening && !_isProcessing) {
          _captureAndSendToAPI();
        }
      });
    }
  }

  Future<void> _captureAndSendToAPI() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;

    _isProcessing = true;
    try {
      XFile picture = await _cameraController!.takePicture();
      String endpoint = _isArabicMode ? "arabic" : "english";
      String apiUrl = "https://sobhy2004-sign-language-translator.hf.space/predict/$endpoint";

      var request = http.MultipartRequest('POST', Uri.parse(apiUrl));
      request.files.add(await http.MultipartFile.fromPath('file', picture.path));

      var streamedResponse = await request.send();
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        var jsonResponse = jsonDecode(response.body);
        
        bool isAboveThreshold = jsonResponse['above_threshold'] ?? false;
        String predictedChar = jsonResponse['predicted_char'] ?? "";

        if (isAboveThreshold && predictedChar.isNotEmpty) {
          _handleConfirmedWord(predictedChar);
        }
      }
    } catch (e) {
      debugPrint("🚨 API Error: $e");
    } finally {
      _isProcessing = false;
    }
  }

  void _handleConfirmedWord(String word) {
    setState(() {
      if (_finalSentence == "I need help with...") _finalSentence = "";

      if (word.toLowerCase() == "space" || word == "مسافة") {
        _finalSentence += " ";
      } else if (word.toLowerCase() == "del" || word == "مسح") {
        if (_finalSentence.isNotEmpty) {
          _finalSentence = _finalSentence.substring(0, _finalSentence.length - 1);
        }
      } else {
        if (_finalSentence.isEmpty || !_finalSentence.endsWith(word)) {
          _finalSentence += word;
        }
      }
    });
  }

  @override
  void dispose() {
    _captureTimer?.cancel();
    _cameraController?.dispose();
    _flutterTts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return const Scaffold(backgroundColor: Colors.black, body: Center(child: CircularProgressIndicator(color: Colors.blueAccent)));
    }
    final screenHeight = MediaQuery.of(context).size.height;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 🚀 تكبير مساحة الكاميرا لتاخد مساحة أكبر من الشاشة
          Positioned(
            top: 0, left: 0, right: 0, bottom: screenHeight * 0.35,
            child: ClipRRect(borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)), child: CameraPreview(_cameraController!)),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(width: 50 ), 
                    const Row(children: [Icon(Icons.crop_free, color: Colors.blueAccent, size: 20), SizedBox(width: 8), Text("Frame hands clearly to\ntranslate", textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 14))]),
                    GestureDetector(
                      onTap: () {
                        setState(() { _isArabicMode = !_isArabicMode; _finalSentence = ""; });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.blueAccent, width: 1.5)),
                        child: Text(_isArabicMode ? "AR" : "EN", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 0, left: 0, right: 0,
            // 🚀 تصغير الجزء الأبيض وتنسيق المسافات
            child: Container(
              height: screenHeight * 0.38,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              decoration: const BoxDecoration(color: Color(0xFFF8F9FA), borderRadius: BorderRadius.vertical(top: Radius.circular(40))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 50, height: 5, decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(10)))),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(children: [Icon(Icons.circle, color: _isListening ? Colors.blueAccent : Colors.grey, size: 12), const SizedBox(width: 8), Text(_isListening ? "Listening" : "Paused", style: TextStyle(color: _isListening ? Colors.blueAccent : Colors.grey, fontWeight: FontWeight.bold))]),
                      const Icon(Icons.signal_cellular_alt, color: Colors.green),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: Text(_finalSentence, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.black87), maxLines: 2, overflow: TextOverflow.ellipsis)),
                      Container(decoration: const BoxDecoration(color: Color(0xFF5E9EBF), shape: BoxShape.circle), child: IconButton(icon: const Icon(Icons.volume_up, color: Colors.white), onPressed: _speakSentence)),
                    ],
                  ),
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Expanded(child: OutlinedButton.icon(onPressed: () { setState(() { _finalSentence = ""; }); }, icon: const Icon(Icons.cancel_presentation, color: Colors.black54), label: const Text("Clear", style: TextStyle(color: Colors.black87, fontWeight: FontWeight.bold)), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)), side: const BorderSide(color: Colors.white), backgroundColor: Colors.white, elevation: 1))),
                      const SizedBox(width: 15),
                      Expanded(child: OutlinedButton.icon(onPressed: _saveSentenceToFirebase, icon: const Icon(Icons.bookmark, color: Colors.black54), label: const Text("Save", style: TextStyle(color: Colors.black87, fontWeight: FontWeight.bold)), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)), side: const BorderSide(color: Colors.white), backgroundColor: Colors.white, elevation: 1))),
                    ],
                  ),
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Column(mainAxisSize: MainAxisSize.min, children: [IconButton(icon: const Icon(Icons.keyboard, color: Colors.grey, size: 26), onPressed: () {}), const Text("Type", style: TextStyle(color: Colors.grey, fontSize: 11))]),
                      GestureDetector(
                        onTap: () { setState(() { _isListening = !_isListening; }); },
                        child: Container(
                          padding: const EdgeInsets.all(15),
                          decoration: BoxDecoration(color: const Color(0xFF5E9EBF), shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.blue.withValues(alpha: 0.3), blurRadius: 10, spreadRadius: 2)]),
                          child: Icon(_isListening ? Icons.videocam : Icons.videocam_off, color: Colors.white, size: 30),
                        ),
                      ),
                      Column(mainAxisSize: MainAxisSize.min, children: [IconButton(icon: const Icon(Icons.flip_camera_ios, color: Colors.grey, size: 26), onPressed: () {}), const Text("Flip", style: TextStyle(color: Colors.grey, fontSize: 11))]),
                    ],
                  ),
                  const SizedBox(height: 5),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}