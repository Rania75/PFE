import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

// ← Adaptez ce chemin selon votre structure de projet
import 'User.dart';

class SetContactsDetails extends StatefulWidget {
  const SetContactsDetails({Key? key}) : super(key: key);

  @override
  _SetContactsDetailsState createState() => _SetContactsDetailsState();
}

class _SetContactsDetailsState extends State<SetContactsDetails> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _contact1Name = TextEditingController();
  final TextEditingController _contact1Mobile = TextEditingController();
  final TextEditingController _contact2Name = TextEditingController();
  final TextEditingController _contact2Mobile = TextEditingController();

  bool _isLoading = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.blue,
      body: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SizedBox(height: 40),
                const Center(
                  child: Text(
                    'Contacts d\'urgence',
                    style: TextStyle(
                      fontSize: 28,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Center(
                  child: Text(
                    'Ces contacts seront alertés en cas d\'accident',
                    style: TextStyle(fontSize: 14, color: Colors.white70),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 30),

                // --- Contact 1 ---
                _sectionTitle('Contact 1 :'),
                _buildTextField(
                  controller: _contact1Name,
                  hint: 'Nom complet',
                  icon: Icons.person,
                ),
                const SizedBox(height: 8),
                _buildTextField(
                  controller: _contact1Mobile,
                  hint: 'Numéro de téléphone',
                  icon: Icons.phone,
                  keyboardType: TextInputType.phone,
                ),

                const SizedBox(height: 20),

                // --- Contact 2 ---
                _sectionTitle('Contact 2 :'),
                _buildTextField(
                  controller: _contact2Name,
                  hint: 'Nom complet',
                  icon: Icons.person,
                ),
                const SizedBox(height: 8),
                _buildTextField(
                  controller: _contact2Mobile,
                  hint: 'Numéro de téléphone',
                  icon: Icons.phone,
                  keyboardType: TextInputType.phone,
                ),

                const SizedBox(height: 30),

                // --- Bouton Enregistrer ---
                GestureDetector(
                  onTap: _isLoading ? null : _saveContacts,
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _isLoading ? Colors.grey : Colors.green,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: _isLoading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text(
                      'Enregistrer',
                      style: TextStyle(color: Colors.white, fontSize: 20),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- Sauvegarde dans Firestore ---
  Future<void> _saveContacts() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    FocusScope.of(context).unfocus();

    final String? userEmail = FirebaseAuth.instance.currentUser?.email;
    final String? userId = FirebaseAuth.instance.currentUser?.uid;

    if (userEmail == null || userId == null) {
      setState(() => _isLoading = false);
      return;
    }

    final Map<String, dynamic> contactDetails = {
      'Contact1': {
        'name': _contact1Name.text.trim(),
        'mobile': _contact1Mobile.text.trim(),
      },
      'Contact2': {
        'name': _contact2Name.text.trim(),
        'mobile': _contact2Mobile.text.trim(),
      },
    };

    // Mettre à jour le currentUser local
    currentUser.contactData = contactDetails;

    try {
      // Sauvegarder dans Firestore (utilise l'email comme document ID,
      // identique à l'original Suraksha)
      await FirebaseFirestore.instance
          .collection('users')
          .doc(userEmail)
          .set(contactDetails, SetOptions(merge: true));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Contacts enregistrés avec succès !'),
            backgroundColor: Colors.green,
          ),
        );
        // Remplacez par votre écran d'accueil
        Navigator.of(context).pop();
      }
    } catch (e) {
      print('Erreur sauvegarde contacts: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur : $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }

    setState(() => _isLoading = false);
  }

  // --- Widgets helpers ---
  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 8, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 18,
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8.0),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        cursorColor: Colors.black,
        decoration: InputDecoration(
          filled: true,
          fillColor: Colors.white,
          hintText: hint,
          prefixIcon: Icon(icon, color: Colors.blue),
          contentPadding: const EdgeInsets.fromLTRB(20, 15, 20, 15),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(32.0),
            borderSide: BorderSide.none,
          ),
        ),
        validator: (String? value) {
          if (value == null || value.trim().isEmpty) {
            return 'Ce champ est obligatoire';
          }
          return null;
        },
      ),
    );
  }

  @override
  void dispose() {
    _contact1Name.dispose();
    _contact2Name.dispose();
    _contact1Mobile.dispose();
    _contact2Mobile.dispose();
    super.dispose();
  }
}
