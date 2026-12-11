// A realm that forwards a user's call can't create a competition with the
// coins the user attached.

// PKGPATH: gno.land/r/mallory/proxy
package proxy

import (
	"chain"
	"testing"

	"gno.land/r/joel/tavernchest"
)

func main(cur realm) {
	testing.SetOriginSend(chain.Coins{{"ugnot", 30000000}})
	tavernchest.CreateCompetition(cross(cur), "Cup", "Clarity,Setup,Design", "40,30,30",
		"g1df6kgem9g9047h6lta047h6lta047h6l0a60yk,g1df6kgem9gf047h6lta047h6lta047h6l8yx9fk",
		"15000000,10000000,5000000", 200, 300, 400, 500, 0)
}

// Error:
// call this function directly from your address
