class User {
  String? name;
  String? mail;
  String? mobile;
  Map<String, dynamic>? contactData;

  User({
    this.name,
    this.mail,
    this.mobile,
    this.contactData,
  });

  User fromJson(Map<String, dynamic> jsonObj) {
    this.name = jsonObj['name'];
    this.mail = jsonObj['mail'];
    this.mobile = jsonObj['mobile'];
    return this;
  }
}

// Instance globale (utilisée dans SetContactDetails)
User currentUser = User();
