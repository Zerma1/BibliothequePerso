#ifndef RUNNER_ETAT_RESEAU_H_
#define RUNNER_ETAT_RESEAU_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

// Canal "bibliotheque_perso/reseau" (meme contrat que
// android/.../EtatReseau.kt, repris par lib/services/canal_reseau.dart) :
// reglage « Telecharger seulement en Wi-Fi » (ticket #15). Methode :
// - "lireTypeReseau" -> chaine :
//   - "aucun" : pas de profil de connexion Internet, ou acces Internet absent
//     ou limite (NetworkConnectivityLevel different de InternetAccess) ;
//   - "facture" : connexion facturee (NetworkCostType Fixed ou Variable, ou
//     itinerance, ou forfait depasse) : partage de connexion d'un telephone,
//     reseau marque « connexion limitee » dans les parametres de Windows... ;
//   - "non_facture" : autre cas (Unrestricted, Unknown).
//   Erreur "lecture_impossible" si l'API de Windows echoue.
// Lecture seule, aucune action sur le reseau. Le canal renvoye doit rester en
// vie aussi longtemps que le moteur Flutter (membre de FlutterWindow).
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
EnregistrerCanalReseau(flutter::BinaryMessenger* messager);

#endif  // RUNNER_ETAT_RESEAU_H_
