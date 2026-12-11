import 'package:flutter_test/flutter_test.dart';
import 'package:velora/core/db/app_database.dart';
import 'package:velora/features/outlets/data/outlet_queries.dart';

OutletRow _o(
  String id,
  String dist,
  String name, {
  String? owner,
  String? phone,
  String? area,
}) => OutletRow(
  id: id,
  distributorId: dist,
  name: name,
  ownerName: owner,
  phone: phone,
  address: null,
  areaName: area,
  lat: null,
  lng: null,
  pendingSync: false,
);

void main() {
  final all = [
    _o('1', 'd1', 'Mayer Doa Store', owner: 'Jamal', area: 'Mirpur'),
    _o('2', 'd1', 'New Rupali Store', phone: '01911000000'),
    _o('3', 'd2', 'Shopno Beauty Point', area: 'Dhanmondi'),
  ];
  List<String> ids(List<OutletRow> r) => r.map((o) => o.id).toList();

  test('no filter keeps everything in order', () {
    expect(ids(filterOutlets(all)), ['1', '2', '3']);
  });

  test('distributor', () {
    expect(ids(filterOutlets(all, distributorId: 'd2')), ['3']);
  });

  test('search by name, owner, phone and area, ignoring case', () {
    expect(ids(filterOutlets(all, query: 'STORE')), ['1', '2']);
    expect(ids(filterOutlets(all, query: 'jamal')), ['1']);
    expect(ids(filterOutlets(all, query: '01911')), ['2']);
    expect(ids(filterOutlets(all, query: 'dhanmondi')), ['3']);
  });

  test('search and distributor together', () {
    expect(ids(filterOutlets(all, query: 'store', distributorId: 'd2')), []);
  });
}
