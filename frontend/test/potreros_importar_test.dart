import 'dart:convert';
import 'dart:typed_data';

import 'package:agro_app/features/potreros/importar.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

const _kml = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2"><Document>
  <Placemark><name>Potrero &amp; Jagüey</name>
    <Polygon><outerBoundaryIs><LinearRing><coordinates>
      -67.5,8.0,0 -67.49,8.0,0 -67.49,8.01,0 -67.5,8.01,0 -67.5,8.0,0
    </coordinates></LinearRing></outerBoundaryIs>
    <innerBoundaryIs><LinearRing><coordinates>-67.497,8.003 -67.496,8.003 -67.496,8.004</coordinates></LinearRing></innerBoundaryIs>
    </Polygon></Placemark>
  <Placemark><name><![CDATA[La Vega]]></name>
    <Polygon><outerBoundaryIs><LinearRing><coordinates>-67.48,8.0 -67.47,8.0 -67.47,8.01</coordinates></LinearRing></outerBoundaryIs></Polygon>
  </Placemark>
  <Placemark><name>Casa</name><Point><coordinates>-67.5,8.0</coordinates></Point></Placemark>
</Document></kml>''';

void main() {
  test('KML: un polígono por potrero, con su nombre, sin repetir el primer punto ni los huecos', () {
    final p = leerPoligonos('finca.kml', _bytes(_kml));
    expect(p, hasLength(2));
    expect(p[0].nombre, 'Potrero & Jagüey');
    expect(p[0].puntos, hasLength(4));
    expect(p[0].puntos.first.latitude, 8.0);
    expect(p[0].puntos.first.longitude, -67.5);
    expect(p[1].nombre, 'La Vega');
    expect(p[1].puntos, hasLength(3));
  });

  test('KMZ: el KML comprimido', () {
    final zip = Archive()..add(ArchiveFile.bytes('doc.kml', utf8.encode(_kml)));
    final p = leerPoligonos('Finca.KMZ', Uint8List.fromList(ZipEncoder().encode(zip)));
    expect(p.map((x) => x.nombre), ['Potrero & Jagüey', 'La Vega']);
  });

  test('GeoJSON: Feature, MultiPolygon y nombre de las propiedades', () {
    final geo = jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': {'nombre': 'Sabana'},
          'geometry': {
            'type': 'Polygon',
            'coordinates': [
              [[-67.5, 8.0], [-67.49, 8.0], [-67.49, 8.01], [-67.5, 8.0]],
            ],
          },
        },
        {
          'type': 'Feature',
          'properties': null,
          'geometry': {
            'type': 'MultiPolygon',
            'coordinates': [
              [[[-67.4, 8.0], [-67.39, 8.0], [-67.39, 8.01]]],
              [[[-67.3, 8.0], [-67.29, 8.0], [-67.29, 8.01]]],
            ],
          },
        },
        {'type': 'Feature', 'properties': {'name': 'Pozo'}, 'geometry': {'type': 'Point', 'coordinates': [-67.5, 8.0]}},
      ],
    });
    final p = leerPoligonos('potreros.geojson', _bytes(geo));
    expect(p, hasLength(3));
    expect(p[0].nombre, 'Sabana');
    expect(p[0].puntos, hasLength(3));
    expect(p[0].puntos[1].longitude, -67.49);
    expect(p[1].nombre, isNull);
  });

  test('un recorrido de GPS largo se reduce a lo que acepta el servidor', () {
    final puntos = [for (var i = 0; i < 2000; i++) '${-67.5 + i * 0.00001},${8.0 + (i % 2) * 0.001}'].join(' ');
    final p = leerPoligonos('cerca.kml', _bytes('<kml><LineString><coordinates>$puntos</coordinates></LineString></kml>'));
    expect(p.single.puntos, hasLength(maxVerticesPotrero));
  });

  test('archivos sin polígonos o rotos dan un mensaje', () {
    expect(() => leerPoligonos('casa.kml', _bytes('<kml><Point><coordinates>-67,8</coordinates></Point></kml>')),
        throwsA(isA<FormatException>().having((e) => e.message, 'mensaje', 'El archivo no trae ningún polígono')));
    expect(() => leerPoligonos('x.geojson', _bytes('{"type": ')), throwsFormatException);
    expect(() => leerPoligonos('x.kml', _bytes('hola')), throwsFormatException);
    expect(() => leerPoligonos('x.kmz', _bytes('no es zip')), throwsFormatException);
    expect(() => leerPoligonos('x.kml', _bytes('<coordinates>-67,95 -66,8 -66,9</coordinates>')), throwsFormatException);
  });
}
