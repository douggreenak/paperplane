import Foundation
import Testing

@testable import PaperplaneCore

@Test func onlyUnitedStatesTailNumbersAreLookedUp() {
    for tail in ["N1", "N619AS", "N12345", "N1234Z", "n5ab"] {
        #expect(FAARegistry.nNumber(tail) == tail.uppercased())
    }
    for tail in ["N0123", "N123456", "N12ABC", "N1I", "C-GABC", "G-EZTH", "N", "ASA65", "N1/2"] {
        #expect(FAARegistry.nNumber(tail) == nil)
    }
}

private let page = """
    <table><caption class="t">N-Number Entered: 100pp</caption>
    <caption class="t">Aircraft Description</caption><tbody>
    <tr><td data-label="">Serial Number</td><td data-label="Serial Number">30164                 </td>
    <td data-label="">Status</td><td data-label="Status">Valid</td></tr>
    <tr><td data-label="">Manufacturer Name</td><td data-label="Manufacturer Name">BOEING   </td>
    <td data-label="Model">737-790</td><td data-label="Mfr Year">2000</td>
    <td data-label="Engine Type">None</td></tr></tbody></table>
    <table><caption class="t">Registered Owner</caption><caption style="color:red"> </caption><tbody>
    <tr><td data-label="Name">SMITH &amp; SONS</td><td data-label="Street">1 PRIVATE ROAD</td></tr></tbody></table>
    """

@Test func registryPagesAreRead() throws {
    let entry = try #require(try FAARegistry.decode(page, registration: "N100PP"))
    #expect(entry.serialNumber == "30164")
    #expect(entry.manufacturer == "BOEING")
    #expect(entry.model == "737-790")
    #expect(entry.yearBuilt == 2000)
    #expect(entry.age(in: 2026) == 26)
    #expect(entry.engine == nil)
    #expect(entry.owner == "SMITH & SONS")
    #expect(entry.page.absoluteString.hasSuffix("nNumberTxt=100PP"))
}

@Test func reservedNumbersHaveNoAircraftAndOtherPagesAreErrors() throws {
    let reserved = "<table><caption>N-Number Entered: 1</caption></table><table><caption>Reserved N-Number</caption>"
    #expect(try FAARegistry.decode(reserved, registration: "N1") == nil)
    #expect(throws: HTTPError.invalidResponse) {
        try FAARegistry.decode("<html>Access Denied</html>", registration: "N1")
    }
}
